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

    /// What five more minutes turned a timer into. A button on the Lock Screen can still have the old one.
    private var followers: [UUID: UUID] = [:]
    private var last: Task<Void, Never>?

    /// One after another, so that Stop right after +5 stops the new one.
    private func inTurn(_ work: @escaping () async throws -> Void) async throws {
        let previous = last
        let task = Task {
            await previous?.value
            try await work()
        }
        last = Task { _ = try? await task.value }
        try await task.value
    }

    private func newest(_ id: UUID) -> UUID {
        var id = id
        while let next = followers[id] { id = next }
        return id
    }

    func start(_ name: String, seconds: TimeInterval) async throws {
        try await inTurn { _ = try await self.set(name, seconds: seconds) }
    }

    /// The new one is set first, so a failure can't lose the timer.
    func addFive(_ shown: BoardTimer) async throws {
        try await inTurn {
            let id = self.newest(shown.id)
            let rings = self.running.first { $0.id == id }?.rings ?? shown.rings
            self.followers[id] = try await self.set(shown.name, seconds: max(0, rings.timeIntervalSinceNow) + 300)
            await self.remove(id)
        }
    }

    func stop(_ id: UUID) async { try? await inTurn { await self.remove(self.newest(id)) } }

    private func set(_ name: String, seconds: TimeInterval) async throws -> UUID {
        note("set \(name) \(seconds)")
        do { let state = try await AlarmManager.shared.requestAuthorization(); note("authorization \(state)") } catch { note("authorization error \(error)") }
        Task {
            note("watching")
            for await alarms in AlarmManager.shared.alarmUpdates { note("update " + alarms.map { "\($0.id.uuidString.prefix(8)) \($0.state) \(String(describing: $0.schedule))" }.joined(separator: " | ")) }
        }
        guard try await AlarmManager.shared.requestAuthorization() == .authorized else { throw HubError.alarmAccess }
        // An alarm at a set time, because iOS gives its own timers a card of their own.
        let rings = Date.now.addingTimeInterval(seconds)
        let title: LocalizedStringResource = "\(name)"
        let attributes = AlarmAttributes(presentation: AlarmPresentation(alert: AlarmSetter.alert(title)),
                                         metadata: TimerMetadata(), tintColor: (Store.shared.settings.theme ?? .forest).palette.accentDeep)
        let id = AlarmSetter.timerID()
        note("scheduling for \(rings)")
        defer { note("set is done") }
        _ = try await AlarmManager.shared.schedule(id: id, configuration: .init(
            countdownDuration: nil, schedule: .fixed(rings), attributes: attributes, stopIntent: AlarmStopped(), secondaryIntent: nil, sound: .default))
        note("scheduled")
        running.append(BoardTimer(id: id, name: name, started: .now, rings: rings))
        await Task.yield()
        await Boards.shared.update(byHand: true)
        return id
    }

    private func remove(_ id: UUID) async {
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

func note(_ text: String) {
    let url = URL(filePath: "/tmp/alarm.log"), line = Data("\(Date.now) \(text)\n".utf8)
    if let file = try? FileHandle(forWritingTo: url) { file.seekToEndOfFile(); file.write(line); try? file.close() } else { try? line.write(to: url) }
}
