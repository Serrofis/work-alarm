import AVFoundation
import Speech

/// Writes down what is said, until it is stopped or it has been quiet for a moment.
@MainActor
final class Dictation: ObservableObject {
    @Published private(set) var isListening = false
    @Published var text = ""
    @Published var problem: String?

    /// The language to listen for. Empty is the iPhone's own.
    static let languages = [("", "Same as the iPhone"), ("en-US", "English"), ("el-GR", "Greek")]

    /// Called when it stopped by itself, with something said.
    var wentQuiet: () -> Void = {}

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silence: Task<Void, Never>?
    private var starting = false

    func start(language: String) async {
        guard !isListening, !starting else { return }
        starting = true
        defer { starting = false }
        problem = nil
        guard await Self.mayListen() else {
            problem = "Allow the microphone and speech recognition for Assistant in the iPhone's Settings."
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: language.isEmpty ? .current : Locale(identifier: language)) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")), recognizer.isAvailable else {
            problem = "Speech recognition isn't available right now."
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            let input = engine.inputNode, format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw BoxError.answer("There is no microphone.") }
            Self.feed(request, from: input, format)
            engine.prepare()
            try engine.start()
            self.request = request
            text = ""
            isListening = true
            task = Self.recognise(recognizer, request) { [weak self] words, ended in
                Task { @MainActor in self?.heard(words, ended) }
            }
            waitForSilence(6)
        } catch {
            stop()
            problem = "The microphone couldn't be used. \(error.localizedDescription)"
        }
    }

    func stop() {
        silence?.cancel()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        request = nil
        task = nil
        guard isListening else { return }
        isListening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func heard(_ words: String?, _ ended: Bool) {
        guard isListening else { return }
        if let words, words != text {
            text = words
            waitForSilence(2.5)
        }
        if ended { finish() }
    }

    private func waitForSilence(_ seconds: Double) {
        silence?.cancel()
        silence = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { finish() }
        }
    }

    private func finish() {
        stop()
        if !text.isEmpty { wentQuiet() }
    }

    // These are called back on other threads, so they mustn't belong to the main one.

    private nonisolated static func feed(_ request: SFSpeechAudioBufferRecognitionRequest, from input: AVAudioInputNode, _ format: AVAudioFormat) {
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
    }

    private nonisolated static func recognise(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest, _ heard: @escaping @Sendable (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            heard(result?.bestTranscription.formattedString, error != nil || result?.isFinal == true)
        }
    }

    private nonisolated static func mayListen() async -> Bool {
        let speech = await withCheckedContinuation { done in SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) } }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }
}
