# Work Alarm

An iPhone app for the calendar, tasks and work shifts, with alarms before each shift and widgets. It needs iOS 26 or later.

It talks to the hub under `/api/cal`, with a key handed over by "Connect iPhone app" in the web calendar's menu. It keeps the last good copy of everything, and a failed sync never clears alarms or events. It syncs when opened, in the background when iOS allows it, and through the "Sync work alarms" action in Shortcuts.

- `Core/`: everything without iOS code: hub requests, day arithmetic, alarm and reminder planning
- `App/`: the app
- `Shared/`: used by the app and the widgets, including the widget views
- `Assistant/`: the assistant, kept apart so that it can become an app of its own
- `Widget/`: the widget extension's entry point
- `Tests/`: run with `swiftc Core/*.swift Assistant/Core/*.swift Tests/main.swift -o /tmp/tests && /tmp/tests`

Each push to `main` publishes an unsigned `WorkAlarm.ipa` and simulator screenshots with made-up data as the latest release.
