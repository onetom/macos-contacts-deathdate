// remembrance: generate a calendar of birthdays and death anniversaries from Contacts.
//
// A contact counts as deceased when it has a custom date whose label is one of
// --labels (default: died, death, deceased, death date). The built-in Birthday field stays
// the source for the birth date.
//
// Only events created by this tool (marked with an x-remembrance:// URL) are
// ever modified or removed, and only from today onward.

import Contacts
import EventKit
import Foundation

let marker = "x-remembrance"

struct Options {
    var calendarName = "Remembrance"
    // "death date" is the label BusyCal recognizes.
    var deathLabels: Set<String> = ["died", "death", "deceased", "death date"]
    var alertOffset: TimeInterval? = 9 * 3600  // seconds after midnight of the day
    var dryRun = false
    var deceasedBirthdays = true
    var preferNicknames = false
}

struct Person {
    let id: String
    let name: String
    let birth: DateComponents?
    let death: DateComponents?
}

struct Planned {
    let kind: String  // "birthday" or "death"
    let personID: String
    let year: Int
    let title: String
    let date: Date
    let notes: String?

    var url: URL {
        let id = personID.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? personID
        return URL(string: "\(marker)://\(kind)/\(id)/\(year)")!
    }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let usage = """
    usage: remembrance [options]
      --calendar NAME        calendar to manage (default: Remembrance; created if missing)
      --labels A,B,C         contact date labels that mean "date of death"
                             (default: died,death,deceased,death date;
                             case-insensitive)
      --alert HH:MM|none     alert time on the day (default: 09:00)
      --skip-deceased-birthdays
                             no birthday events for deceased contacts
      --nicknames            use the contact's nickname when it has one
      --dry-run              only read Contacts and print the planned events
    """

func parseOptions() -> Options {
    var opts = Options()
    var args = Array(CommandLine.arguments.dropFirst())
    func value(_ flag: String) -> String {
        guard !args.isEmpty else { fail("\(flag) needs a value\n\(usage)") }
        return args.removeFirst()
    }
    while !args.isEmpty {
        let arg = args.removeFirst()
        switch arg {
        case "--calendar":
            opts.calendarName = value(arg)
        case "--labels":
            opts.deathLabels = Set(
                value(arg).split(separator: ",").map {
                    $0.trimmingCharacters(in: .whitespaces).lowercased()
                })
        case "--alert":
            let v = value(arg)
            if v == "none" {
                opts.alertOffset = nil
            } else {
                let parts = v.split(separator: ":").compactMap { Int($0) }
                guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1])
                else { fail("--alert expects HH:MM or none") }
                opts.alertOffset = TimeInterval(parts[0] * 3600 + parts[1] * 60)
            }
        case "--skip-deceased-birthdays":
            opts.deceasedBirthdays = false
        case "--nicknames":
            opts.preferNicknames = true
        case "--dry-run":
            opts.dryRun = true
        case "-h", "--help":
            print(usage)
            exit(0)
        default:
            fail("unknown option: \(arg)\n\(usage)")
        }
    }
    return opts
}

// Contacts stores "no year" either as a missing year or as the vCard
// placeholder year 1604.
func realYear(_ dc: DateComponents) -> Int? {
    guard let y = dc.year, y > 1604, y < 9999 else { return nil }
    return y
}

var contactsScanned = 0

func loadPeople(_ opts: Options) throws -> [Person] {
    let keys: [CNKeyDescriptor] = [
        CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
        CNContactNicknameKey as CNKeyDescriptor,
        CNContactOrganizationNameKey as CNKeyDescriptor,
        CNContactBirthdayKey as CNKeyDescriptor,
        CNContactDatesKey as CNKeyDescriptor,
    ]
    var people: [Person] = []
    try CNContactStore().enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { c, _ in
        contactsScanned += 1
        let death = c.dates.first { labeled in
            guard let raw = labeled.label else { return false }
            let label = CNLabeledValue<NSDateComponents>.localizedString(forLabel: raw)
            return opts.deathLabels.contains(
                label.trimmingCharacters(in: .whitespaces).lowercased())
        }.map { $0.value as DateComponents }
        guard c.birthday != nil || death != nil else { return }

        var name = CNContactFormatter.string(from: c, style: .fullName) ?? ""
        if opts.preferNicknames && !c.nickname.isEmpty { name = c.nickname }
        if name.isEmpty { name = c.organizationName }
        if name.isEmpty { name = "(no name)" }
        people.append(Person(id: c.identifier, name: name, birth: c.birthday, death: death))
    }
    return people
}

func plan(_ people: [Person], _ opts: Options, cal: Calendar, today: Date) -> [Planned] {
    let thisYear = cal.component(.year, from: today)

    func occurrence(_ dc: DateComponents, in year: Int) -> Date? {
        guard let month = dc.month, var day = dc.day else { return nil }
        if month == 2 && day == 29,
            let feb = cal.date(from: DateComponents(year: year, month: 2, day: 1)),
            cal.range(of: .day, in: .month, for: feb)?.count == 28
        {
            day = 28
        }
        return cal.date(from: DateComponents(year: year, month: month, day: day))
    }

    var out: [Planned] = []
    for p in people {
        let birthYear = p.birth.flatMap(realYear)
        let deathYear = p.death.flatMap(realYear)
        var notes: String? = nil
        if p.death != nil {
            notes = "\(birthYear.map(String.init) ?? "?") - \(deathYear.map(String.init) ?? "?")"
        }

        for year in [thisYear, thisYear + 1] {
            if let b = p.birth, let date = occurrence(b, in: year), date >= today,
                p.death == nil || opts.deceasedBirthdays
            {
                let age = birthYear.map { year - $0 }
                if age == nil || age! > 0 {
                    let title: String
                    switch (p.death != nil, age) {
                    case (false, let age?): title = "\(p.name) turns \(age)"
                    case (false, nil): title = "\(p.name)'s birthday"
                    case (true, let age?): title = "\(p.name) would have been \(age)"
                    case (true, nil): title = "\(p.name)'s birthday (in memory)"
                    }
                    out.append(
                        Planned(
                            kind: "birthday", personID: p.id, year: year, title: title,
                            date: date, notes: notes))
                }
            }
            if let d = p.death, let date = occurrence(d, in: year), date >= today {
                let years = deathYear.map { year - $0 }
                if years == nil || years! > 0 {
                    let title: String
                    if let years {
                        title = "\(p.name) - \(years) year\(years == 1 ? "" : "s") since passing"
                    } else {
                        title = "\(p.name) - day of passing"
                    }
                    out.append(
                        Planned(
                            kind: "death", personID: p.id, year: year, title: title,
                            date: date, notes: notes))
                }
            }
        }
    }
    return out.sorted { ($0.date, $0.title) < ($1.date, $1.title) }
}

func managedCalendar(_ store: EKEventStore, named name: String) throws -> EKCalendar {
    if let existing = store.calendars(for: .event).first(where: {
        $0.title == name && $0.allowsContentModifications
    }) {
        return existing
    }
    let created = EKCalendar(for: .event, eventStore: store)
    created.title = name
    guard
        let source = store.defaultCalendarForNewEvents?.source
            ?? store.sources.first(where: { $0.sourceType == .local })
    else { fail("no calendar account available to create '\(name)' in") }
    created.source = source
    try store.saveCalendar(created, commit: true)
    print("created calendar '\(name)' in account '\(source.title)'")
    return created
}

func sync(_ planned: [Planned], _ opts: Options, cal: Calendar, today: Date) async throws {
    let store = EKEventStore()
    guard try await store.requestFullAccessToEvents() else {
        fail("no access to Calendar (System Settings > Privacy & Security > Calendars)")
    }
    let calendar = try managedCalendar(store, named: opts.calendarName)

    let thisYear = cal.component(.year, from: today)
    let end = cal.date(from: DateComponents(year: thisYear + 2, month: 1, day: 1))!
    let predicate = store.predicateForEvents(withStart: today, end: end, calendars: [calendar])

    var existing: [String: EKEvent] = [:]
    var removed = 0
    for event in store.events(matching: predicate) where event.url?.scheme == marker {
        let key = event.url!.absoluteString
        if existing[key] == nil {
            existing[key] = event
        } else {
            try store.remove(event, span: .thisEvent, commit: false)  // duplicate
            removed += 1
        }
    }

    var added = 0
    var updated = 0
    for p in planned {
        let event: EKEvent
        if let found = existing.removeValue(forKey: p.url.absoluteString) {
            if found.title == p.title && cal.isDate(found.startDate, inSameDayAs: p.date)
                && found.notes == p.notes
                && found.alarms?.first?.relativeOffset == opts.alertOffset
            {
                continue
            }
            event = found
            updated += 1
        } else {
            event = EKEvent(eventStore: store)
            event.calendar = calendar
            event.url = p.url
            added += 1
        }
        event.title = p.title
        event.isAllDay = true
        event.startDate = p.date
        event.endDate = p.date
        event.notes = p.notes
        event.alarms = opts.alertOffset.map { [EKAlarm(relativeOffset: $0)] }
        try store.save(event, span: .thisEvent, commit: false)
    }
    for stale in existing.values {
        try store.remove(stale, span: .thisEvent, commit: false)
        removed += 1
    }
    try store.commit()
    print(
        "\(opts.calendarName): \(added) added, \(updated) updated, \(removed) removed, "
            + "\(planned.count - added - updated) unchanged")
}

@main
struct Remembrance {
    static func main() async {
        let opts = parseOptions()
        let cal = Calendar(identifier: .gregorian)
        let today = cal.startOfDay(for: Date())
        do {
            guard try await CNContactStore().requestAccess(for: .contacts) else {
                fail("no access to Contacts (System Settings > Privacy & Security > Contacts)")
            }
            let people = try loadPeople(opts)
            let planned = plan(people, opts, cal: cal, today: today)
            if opts.dryRun {
                let fmt = DateFormatter()
                fmt.dateFormat = "yyyy-MM-dd"
                for p in planned { print("\(fmt.string(from: p.date))  \(p.title)") }
                let deceased = people.filter { $0.death != nil }.count
                print(
                    "\(planned.count) events; \(contactsScanned) contacts scanned, "
                        + "\(people.count) with dates, \(deceased) with a date of death")
            } else {
                try await sync(planned, opts, cal: cal, today: today)
            }
        } catch {
            fail("error: \(error.localizedDescription)")
        }
    }
}
