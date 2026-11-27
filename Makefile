LABEL = local.remembrance-calendar
AGENT = $(HOME)/Library/LaunchAgents/$(LABEL).plist
BIN   = $(CURDIR)/remembrance

remembrance: remembrance.swift Info.plist
	swiftc -O -parse-as-library remembrance.swift -o remembrance \
		-Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker Info.plist
	codesign --force --sign - --identifier $(LABEL) remembrance

dry-run: remembrance
	./remembrance --dry-run

run: remembrance
	./remembrance

# Nightly run at 04:00 (and at login).
install: remembrance
	sed -e 's|__BIN__|$(BIN)|' -e 's|__HOME__|$(HOME)|g' $(LABEL).plist > $(AGENT)
	-launchctl bootout gui/$$(id -u)/$(LABEL) 2>/dev/null
	launchctl bootstrap gui/$$(id -u) $(AGENT)

uninstall:
	-launchctl bootout gui/$$(id -u)/$(LABEL)
	rm -f $(AGENT)

.PHONY: dry-run run install uninstall
