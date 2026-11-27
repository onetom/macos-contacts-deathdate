# macos-contacts-deathdate

macOS Contacts has a Birthday field but no date of death, so Calendar keeps
announcing birthdays of people who have passed away, and never reminds you of
the day they died.

`remembrance` reads Contacts and maintains a calendar (default name:
`Remembrance`) that replaces the built-in Birthdays calendar:

| Contact                         | Event                                  |
|---------------------------------|----------------------------------------|
| living, birth year known        | `Anna turns 40`                        |
| living, no birth year           | `Anna's birthday`                      |
| deceased, on the birthday       | `Dad would have been 87`               |
| deceased, on the day of passing | `Dad - 12 years since passing`         |

## Marking a contact as deceased

In Contacts, edit the card and add a date field (Card > Add Field > Date),
then change its label to the custom label `died` (`death`, `deceased` and
BusyCal's `death date` also work; see `--labels`). Leave the Birthday field as it is. The year is optional.

## Build and run

Requires the Xcode command line tools (`swiftc`).

    make dry-run     # print the planned events, touch nothing
    make run         # create/update the calendar
    make install     # run nightly at 04:00 via launchd
    make uninstall

Then turn off the built-in calendar: Calendar > Settings > General >
"Show Birthdays calendar".

macOS asks for Contacts and Calendar access on first run. Access is granted
per launching app, so the launchd job asks once more on its first run.
Rebuilding the binary can invalidate that grant.

## Options

    --calendar NAME             calendar to manage (created if missing)
    --labels A,B,C              date labels meaning "date of death"
    --alert HH:MM|none          alert time on the day (default 09:00)
    --skip-deceased-birthdays   no birthday events for deceased contacts
    --nicknames                 use the contact's nickname when it has one
    --dry-run                   only read Contacts and print the plan

To pass options to the nightly job, add them to `ProgramArguments` in
`local.remembrance-calendar.plist` before `make install`.

## How it behaves

- Events are generated from today through the end of next year; each run
  adds, updates or removes only what changed, so sync traffic stays small.
- Only events this tool created (marked with an `x-remembrance://` URL) are
  ever changed or removed. Past events are left as they are.
- The calendar is created in the account of your default calendar, so with
  iCloud it syncs to all devices.
- Feb 29 dates fall on Feb 28 in non-leap years.

## License

MIT, see [LICENSE](LICENSE).
