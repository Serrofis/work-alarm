import SwiftUI

struct ContentView: View {
    @ObservedObject private var sync = AlarmSync.shared

    var body: some View {
        NavigationStack {
            List {
                if let message = sync.errorMessage {
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }

                Section {
                    if sync.shifts.isEmpty {
                        Text("No upcoming shifts.").foregroundStyle(.secondary)
                    }
                    ForEach(sync.shifts) { shift in
                        Toggle(isOn: Binding(
                            get: { !sync.skipped.contains(shift.start) },
                            set: { on in
                                sync.setSkipped(shift, !on)
                                Task { await sync.sync() }
                            })) { ShiftRow(shift: shift) }
                    }
                } header: {
                    Text("Next shifts")
                } footer: {
                    Text("\(sync.alarmsSet) alarms set. Turn a shift off to skip its alarms.")
                }

                Section("EM Shifts sheet") {
                    if let read = sync.sheetRead {
                        LabeledContent("Read by the box") { Text(read, format: .dateTime.weekday().hour().minute()) }
                    }
                    if let last = sync.lastSync {
                        LabeledContent("Alarms checked") { Text(last, format: .dateTime.weekday().hour().minute()) }
                    }
                    Button("Sync now") { Task { await sync.sync() } }
                }
            }
            .navigationTitle("Work Alarm")
            .refreshable { await sync.sync() }
        }
    }
}

private struct ShiftRow: View {
    let shift: Shift

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(shift.start, format: .dateTime.weekday(.wide).day().month().hour().minute()).font(.headline)
            Text(AlarmPlanner.leadTimes
                .map { shift.start.addingTimeInterval(TimeInterval(-$0 * 60)).formatted(date: .omitted, time: .shortened) }
                .joined(separator: "  ·  "))
                .font(.subheadline.monospacedDigit())
        }
    }
}
