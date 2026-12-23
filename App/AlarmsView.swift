import SwiftUI

struct AlarmsView: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var store = Store.shared
    @State private var editing = false
    @State private var makingRingtone = UserDefaults.standard.string(forKey: "sound") != nil

    var body: some View {
        let shifts = store.snapshot.shifts.filter { $0.start > .now }
        Page(title: "Alarms") {
            Button("Change times") { editing = true }.foregroundStyle(palette.accent)
        } content: {
            if let next = shifts.first {
                Text(next.start.formatted(.dateTime.weekday(.wide).day()) + ", shift at " + next.start.clock).foregroundStyle(palette.muted).padding(.bottom, 10)
                ForEach(store.settings.leads, id: \.self) { lead in
                    let time = next.start.addingTimeInterval(TimeInterval(-lead * 60))
                    Toggle(isOn: Binding(get: { !store.settings.alarmsOff.contains(time) }, set: { on in
                        if on { store.settings.alarmsOff.remove(time) } else { store.settings.alarmsOff.insert(time) }
                    })) {
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            Text(time.clock).font(.manrope(38, .semibold)).monospacedDigit()
                            Text("\(lead) min before").foregroundStyle(palette.muted)
                        }
                    }
                    .disabled(store.settings.skipped.contains(next.start) || time <= .now)
                    .padding(.vertical, 9)
                    .row()
                }
            } else {
                Text("No upcoming shifts").foregroundStyle(palette.muted).row()
            }
            TimersSection().padding(.top, 26)
            Button { makingRingtone = true } label: {
                HStack {
                    Label("Ringtone maker", systemImage: "bell.and.waves.left.and.right")
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(palette.muted)
                }
                .row()
            }
            .buttonStyle(.plain)
            .padding(.top, 14)
            if !shifts.isEmpty {
                Text("Shifts").font(.manrope(19, .bold)).padding(.top, 26).padding(.bottom, 8)
                ForEach(shifts) { shift in
                    let skipped = store.settings.skipped.contains(shift.start)
                    Toggle(isOn: Binding(get: { !skipped }, set: { on in
                        if on { store.settings.skipped.remove(shift.start) } else { store.settings.skipped.insert(shift.start) }
                    })) {
                        HStack {
                            Text(shift.start, format: .dateTime.weekday(.abbreviated).day().month())
                            Spacer()
                            Text(skipped ? "Skipped" : shift.start.clock + "–" + shift.end.clock).foregroundStyle(palette.muted).padding(.trailing, 10)
                        }
                    }
                    .padding(.vertical, 7)
                    .row()
                }
            }
            Text("\(store.snapshot.alarms.count) alarms are set. They ring in silent mode and Focus too.").font(.manrope(14)).foregroundStyle(palette.muted).padding(.top, 18)
        }
        .tint(palette.accentDeep)
        .sheet(isPresented: $makingRingtone) { RingtoneView().preferredColorScheme(.dark).tint(palette.accent).environment(\.palette, palette) }
        .sheet(isPresented: $editing) { LeadsEditor(leads: store.settings.leads).preferredColorScheme(.dark).tint(palette.accent) }
    }
}

struct LeadsEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var leads: [Int]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(leads.indices, id: \.self) { index in
                        Stepper("\(leads[index]) min before", value: $leads[index], in: 1...240, step: leads[index] % 5 == 0 ? 5 : 1)
                    }
                    .onDelete { leads.remove(atOffsets: $0) }
                    if leads.count < 5 { Button("Add an alarm") { leads.append(max(5, (leads.min() ?? 35) - 5)) } }
                } footer: {
                    Text("These apply to every shift. Swipe one to the left to remove it.")
                }
                Button("Back to 30, 20 and 10") { leads = AlarmPlanner.usualLeads }
            }
            .navigationTitle("Alarm times")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Store.shared.settings.leads = Set(leads).sorted(by: >)
                        dismiss()
                    }
                }
            }
        }
    }
}
