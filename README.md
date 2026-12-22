# Work Alarm

An iPhone app that rings 30, 20 and 10 minutes before each work shift.

It reads shift times from the hub (`GET /api/cal/shifts`) and sets system alarms with AlarmKit, so it needs iOS 26 or later. It syncs when opened, in the background when iOS allows it, and through the "Sync work alarms" action in Shortcuts.

- `Core/`: the shift feed and alarm planning, without any iOS code
- `App/`: the app itself
- `Tests/`: run with `swiftc Core/*.swift Tests/main.swift -o /tmp/tests && /tmp/tests`

Each push to `main` builds an unsigned `WorkAlarm.ipa`, published as the latest release.
