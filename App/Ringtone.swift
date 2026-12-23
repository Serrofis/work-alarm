import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

/// Cuts a piece of an audio file into a ringtone. Apps can't set one themselves: iOS has "Use as Ringtone" for that in the share sheet,
/// for audio files of up to 30 seconds.
@MainActor
final class RingtoneMaker: ObservableObject {
    static let longest = 29.5
    static let bars = 110

    @Published var name = ""
    @Published private(set) var duration = 0.0
    @Published private(set) var peaks: [Float] = []
    @Published var start = 0.0 { didSet { changed() } }
    @Published var length = RingtoneMaker.longest { didSet { changed() } }
    @Published var fades = true { didSet { changed() } }
    @Published private(set) var isPlaying = false
    @Published private(set) var isBusy = false
    @Published private(set) var made: URL?
    @Published var problem: String?

    private var asset: AVURLAsset?
    private var player: AVPlayer?
    private var ending: Any?

    private func changed() {
        stop()
        made = nil
    }

    func open(_ picked: URL) async {
        stop()
        isBusy = true
        defer { isBusy = false }
        problem = nil
        do {
            let allowed = picked.startAccessingSecurityScopedResource()
            defer { if allowed { picked.stopAccessingSecurityScopedResource() } }
            let copy = URL.temporaryDirectory.appending(path: "ringtone-source").appendingPathExtension(picked.pathExtension)
            try? FileManager.default.removeItem(at: copy)
            try FileManager.default.copyItem(at: picked, to: copy)

            let new = AVURLAsset(url: copy, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            guard try await !new.load(.hasProtectedContent) else { throw HubError.answer("That file is copy-protected, so it can't become a ringtone.") }
            guard try await !new.loadTracks(withMediaType: .audio).isEmpty else { throw HubError.answer("There is no sound in that file.") }
            let seconds = try await new.load(.duration).seconds
            guard seconds.isFinite, seconds >= 1 else { throw HubError.answer("That file is too short.") }
            peaks = try await Self.peaks(new, seconds)
            asset = new
            duration = seconds
            name = String(picked.deletingPathExtension().lastPathComponent.prefix(60))
            length = min(Self.longest, seconds)
            start = 0
        } catch let error as HubError {
            problem = error.localizedDescription
        } catch {
            problem = "That file couldn't be opened. \(error.localizedDescription)"
        }
    }

    /// The loudest moment in each of the bars.
    private nonisolated static func peaks(_ asset: AVURLAsset, _ seconds: Double) async throws -> [Float] {
        let rate = 8000.0
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return [] }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? HubError.answer("") }
        var peaks = [Float](repeating: 0, count: bars), index = 0
        let perBar = max(1, Int(seconds * rate) / bars)
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            var samples = [Int16](repeating: 0, count: CMBlockBufferGetDataLength(block) / 2)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: samples.count * 2, destination: &samples)
            for sample in samples {
                let bar = min(index / perBar, bars - 1)
                peaks[bar] = max(peaks[bar], abs(Float(sample)) / 32_768)
                index += 1
            }
        }
        let loudest = max(peaks.max() ?? 0, 0.01)
        return peaks.map { $0 / loudest }
    }

    func moveStart(to seconds: Double) { start = min(max(0, (seconds * 10).rounded() / 10), max(0, duration - length)) }

    func setLength(_ seconds: Double) {
        length = min(seconds, duration)
        if start + length > duration { moveStart(to: duration - length) }
    }

    // MARK: Listening

    private var range: CMTimeRange {
        CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), duration: CMTime(seconds: length, preferredTimescale: 600))
    }

    /// Turns the sound down over the last two seconds.
    private func mix(_ asset: AVURLAsset) async throws -> AVAudioMix? {
        guard fades, let track = try await asset.loadTracks(withMediaType: .audio).first else { return nil }
        let fade = min(2, length / 2)
        let volume = AVMutableAudioMixInputParameters(track: track)
        volume.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0, timeRange: CMTimeRange(start: range.end - CMTime(seconds: fade, preferredTimescale: 600), end: range.end))
        let mix = AVMutableAudioMix()
        mix.inputParameters = [volume]
        return mix
    }

    func play() async {
        guard let asset else { return }
        stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        let item = AVPlayerItem(asset: asset)
        item.audioMix = try? await mix(asset)
        item.forwardPlaybackEndTime = range.end
        let player = AVPlayer(playerItem: item)
        self.player = player
        ending = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
        await player.seek(to: range.start, toleranceBefore: .zero, toleranceAfter: .zero)
        guard self.player === player else { return }
        player.play()
        isPlaying = true
    }

    func stop() {
        if let ending { NotificationCenter.default.removeObserver(ending) }
        ending = nil
        player?.pause()
        player = nil
        if isPlaying { isPlaying = false }
    }

    // MARK: Making it

    /// The file goes to the app's own folder, which the Files app shows too.
    func make() async {
        guard let asset, let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { return }
        stop()
        isBusy = true
        defer { isBusy = false }
        problem = nil
        let title = name.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.newlines)).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        let file = URL.documentsDirectory.appending(path: title.isEmpty ? "Ringtone" : title).appendingPathExtension("m4a")
        do {
            session.timeRange = range
            session.audioMix = try await mix(asset)
            try? FileManager.default.removeItem(at: file)
            try await session.export(to: file, as: .m4a)
            made = file
        } catch {
            problem = "The ringtone couldn't be made. \(error.localizedDescription)"
        }
    }
}

struct RingtoneView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @StateObject private var maker = RingtoneMaker()
    @State private var picking = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if maker.duration == 0 {
                        Text("Pick a song or a sound, choose the best part, and set it as your ringtone.")
                        button("Choose a file", "music.note") { picking = true }
                    } else {
                        editor
                    }
                    if maker.isBusy { ProgressView().frame(maxWidth: .infinity) }
                    if let problem = maker.problem { Text(problem).foregroundStyle(palette.event) }
                }
                .font(.manrope(17))
                .foregroundStyle(palette.text)
                .padding(24)
            }
            .background(palette.backdrop.ignoresSafeArea())
            .navigationTitle("Ringtone maker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                if maker.duration > 0 { ToolbarItem(placement: .primaryAction) { Button("Other file") { picking = true } } }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio, .movie]) { result in
            switch result {
            case let .success(file): Task { await maker.open(file) }
            case let .failure(error): maker.problem = error.localizedDescription
            }
        }
        .onDisappear { maker.stop() }
        #if DEBUG
        .task { if let sample = UserDefaults.standard.string(forKey: "sound") { await maker.open(URL(filePath: sample)) } }   // For the UI test.
        #endif
    }

    @ViewBuilder private var editor: some View {
        TextField("Name", text: $maker.name)
            .font(.manrope(22, .bold))
            .submitLabel(.done)
        Waveform(maker: maker).frame(height: 96)
        HStack {
            Button("Earlier", systemImage: "minus.circle") { maker.moveStart(to: maker.start - 0.5) }
            Spacer()
            Text("\(clock(maker.start)) to \(clock(maker.start + maker.length))").monospacedDigit()
            Spacer()
            Button("Later", systemImage: "plus.circle") { maker.moveStart(to: maker.start + 0.5) }
        }
        .labelStyle(.iconOnly).font(.manrope(19, .semibold))
        VStack(alignment: .leading, spacing: 4) {
            Text("\(Int(maker.length)) seconds").foregroundStyle(palette.muted)
            let most = min(RingtoneMaker.longest, maker.duration)
            if most > 5 {
                Slider(value: Binding(get: { maker.length }, set: { maker.setLength($0) }), in: 5...most).accessibilityLabel("Length")
            }
        }
        Toggle("Fade out at the end", isOn: $maker.fades)
        if let made = maker.made {
            ShareLink(item: made) { label("Set as ringtone", "bell.badge", filled: true) }
            Text("Then tap **Use as Ringtone**. If you don't see it, tap More at the end of the row.").foregroundStyle(palette.muted)
            VStack(alignment: .leading, spacing: 6) {
                Text("Not there? The Files app has it too. Hold the ringtone, tap Share, then Use as Ringtone.").foregroundStyle(palette.muted)
                Button("Show it in Files") {
                    var link = URLComponents(url: made.deletingLastPathComponent(), resolvingAgainstBaseURL: false)
                    link?.scheme = "shareddocuments"
                    if let link = link?.url { UIApplication.shared.open(link) }
                }
            }
            .font(.manrope(15))
        } else {
            HStack(spacing: 10) {
                Button { if maker.isPlaying { maker.stop() } else { Task { await maker.play() } } } label: {
                    label(maker.isPlaying ? "Stop" : "Listen", maker.isPlaying ? "stop.fill" : "play.fill", filled: false)
                }
                Button { Task { await maker.make() } } label: { label("Make it", "scissors", filled: true) }.disabled(maker.isBusy)
            }
            .buttonStyle(.plain)
        }
    }

    private func button(_ title: String, _ image: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { label(title, image, filled: true) }.buttonStyle(.plain)
    }
    private func label(_ title: String, _ image: String, filled: Bool) -> some View {
        Label(title, systemImage: image).font(.manrope(17, .bold))
            .foregroundStyle(filled ? palette.background : palette.text)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(filled ? palette.accent : palette.track, in: .capsule)
    }

    private func clock(_ seconds: Double) -> String {
        let tenths = Int((seconds * 10).rounded())
        return String(format: "%d:%02d.%d", tenths / 600, tenths / 10 % 60, tenths % 10)
    }
}

/// The whole file, with the chosen part lit up. A tap or drag puts the middle of that part there.
private struct Waveform: View {
    @Environment(\.palette) private var palette
    @ObservedObject var maker: RingtoneMaker

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width, from = maker.start / maker.duration, to = (maker.start + maker.length) / maker.duration
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 12).fill(palette.track)
                    .frame(width: max(6, width * (to - from))).offset(x: width * from)
                HStack(alignment: .center, spacing: 1) {
                    ForEach(maker.peaks.indices, id: \.self) { index in
                        let place = (Double(index) + 0.5) / Double(maker.peaks.count)
                        Capsule().fill(place >= from && place <= to ? palette.accent : palette.muted.opacity(0.5))
                            .frame(maxWidth: .infinity).frame(height: max(3, geometry.size.height * 0.86 * CGFloat(maker.peaks[index])))
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { maker.moveStart(to: $0.location.x / width * maker.duration - maker.length / 2) })
        }
        .accessibilityElement()
        .accessibilityLabel("Part of the file")
        .accessibilityValue("From \(Int(maker.start)) seconds")
        .accessibilityAdjustableAction { maker.moveStart(to: maker.start + ($0 == .increment ? 1 : -1)) }
    }
}
