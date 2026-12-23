import AlarmKit
import SwiftUI

struct TimerPreset: Codable, Hashable {
    var name: String
    var minutes: Int

    static let usual = [TimerPreset(name: "Laundry", minutes: 60), TimerPreset(name: "Oven", minutes: 20), TimerPreset(name: "Nap", minutes: 25)]
}

/// Timers that ring like the work alarms.
@MainActor
final class Timers: ObservableObject {
    static let shared = Timers()

    @Published private(set) var running: [BoardTimer] { didSet { save(running, "timers") } }
    @Published var presets: [TimerPreset] { didSet { save(presets, "timerPresets") } }

    private init() {
        func load<Value: Decodable>(_ key: String) -> Value? { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) } }
        running = load("timers") ?? []
        presets = load("timerPresets") ?? TimerPreset.usual
    }

    private func save(_ value: some Encodable, _ key: String) { UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key) }

    func start(_ name: String, seconds: TimeInterval) async throws {
        guard try await AlarmManager.shared.requestAuthorization() == .authorized else { throw HubError.alarmAccess }
        // An alarm at a set time, because iOS gives its own timers a card of their own.
        let rings = Date.now.addingTimeInterval(seconds)
        let title: LocalizedStringResource = "\(name)"
        let attributes = AlarmAttributes(presentation: AlarmPresentation(alert: AlarmSetter.alert(title)),
                                         metadata: TimerMetadata(), tintColor: (Store.shared.settings.theme ?? .forest).palette.accentDeep)
        let id = AlarmSetter.timerID()
        _ = try await AlarmManager.shared.schedule(id: id, configuration: .init(
            countdownDuration: nil, schedule: .fixed(rings), attributes: attributes, stopIntent: AlarmStopped(), secondaryIntent: nil, sound: .default))
        running.append(BoardTimer(id: id, name: name, started: .now, rings: rings))
        await Boards.shared.update(byHand: true)
    }

    func stop(_ id: UUID) async {
        // A ringing one has to be stopped, a waiting one cancelled.
        try? AlarmManager.shared.stop(id: id)
        try? AlarmManager.shared.cancel(id: id)
        running.removeAll { $0.id == id }
        await Boards.shared.update()
    }

    /// Forgets timers that were stopped outside the app.
    func tidy() {
        guard let alarms = try? AlarmManager.shared.alarms else { return }
        let ids = Set(alarms.map(\.id))
        if running.contains(where: { !ids.contains($0.id) }) { running.removeAll { !ids.contains($0.id) } }
    }
}

struct TimersSection: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var timers = Timers.shared
    @State private var adding = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Timers").font(.manrope(19, .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("New timer") { adding = true }.foregroundStyle(palette.accent)
            }
            .padding(.bottom, 10)
            ForEach(timers.running) { timer in
                HStack {
                    Text(timer.name).lineLimit(1)
                    Spacer()
                    if timer.rings > .now { Text(timerInterval: Date.now...timer.rings, countsDown: true).monospacedDigit().multilineTextAlignment(.trailing).foregroundStyle(palette.accent) }
                    Button("Stop") { Task { await timers.stop(timer.id) } }.foregroundStyle(palette.muted).padding(.leading, 12)
                }
                .row()
            }
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(timers.presets, id: \.self) { preset in
                        Button { start(preset) } label: {
                            Text("\(preset.name) \(preset.minutes) min").font(.manrope(15, .semibold)).padding(.horizontal, 16).padding(.vertical, 11).background(palette.track, in: .capsule)
                        }
                        .contextMenu { Button("Remove", systemImage: "trash", role: .destructive) { timers.presets.removeAll { $0 == preset } } }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .padding(.vertical, 8)
            if let problem { Text(problem).font(.manrope(14)).foregroundStyle(palette.event) }
        }
        .buttonStyle(.plain)
        .onAppear { timers.tidy() }
        .sheet(isPresented: $adding) {
            TimerEditor { preset, keep in
                if keep && !timers.presets.contains(preset) { timers.presets.append(preset) }
                start(preset)
            }
            .preferredColorScheme(.dark).tint(palette.accent)
        }
    }

    private func start(_ preset: TimerPreset) {
        problem = nil
        Task {
            do { try await timers.start(preset.name, seconds: TimeInterval(preset.minutes * 60)) } catch { problem = error.localizedDescription }
        }
    }
}

private struct TimerEditor: View {
    @Environment(\.dismiss) private var dismiss
    var start: (TimerPreset, Bool) -> Void
    @State private var name = ""
    @State private var minutes = 30
    @State private var keep = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                Picker("Minutes", selection: $minutes) { ForEach(1...240, id: \.self) { Text("\($0) min").tag($0) } }.pickerStyle(.wheel)
                Toggle("Keep as a button", isOn: $keep)
            }
            .navigationTitle("New timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        start(TimerPreset(name: trimmed.isEmpty ? "Timer" : trimmed, minutes: minutes), keep)
                        dismiss()
                    }
                }
            }
        }
    }
}
