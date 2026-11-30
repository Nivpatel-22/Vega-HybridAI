import Foundation
import Combine
import AVFoundation
import Speech

private nonisolated final class SpeechAudioWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.sarnavv.vega.voice.worker", qos: .userInitiated)
    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var speechRecognizer: SFSpeechRecognizer?
    private var activeSessionID = UUID()

    static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { @Sendable status in
                continuation.resume(returning: status)
            }
        }
    }

    static func requestMicrophonePermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    func start(
        onStarted: @escaping @Sendable () -> Void,
        onTranscript: @escaping @Sendable (String, Bool) -> Void,
        onError: @escaping @Sendable (String) -> Void
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopInternal()

            let sessionID = UUID()
            self.activeSessionID = sessionID

            let recognizer = self.speechRecognizer
                ?? SFSpeechRecognizer()
                ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
            self.speechRecognizer = recognizer

            guard let recognizer, recognizer.isAvailable else {
                onError("Speech recognizer is temporarily unavailable.")
                return
            }

            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.record, mode: .measurement, options: .duckOthers)
                try session.setActive(true, options: .notifyOthersOnDeactivation)

                let engine = AVAudioEngine()
                let inputNode = engine.inputNode
                let hwFormat = inputNode.outputFormat(forBus: 0)
                guard hwFormat.sampleRate > 0, hwFormat.channelCount > 0 else {
                    try? session.setActive(false, options: .notifyOthersOnDeactivation)
                    onError("Microphone input is currently unavailable.")
                    return
                }

                let request = SFSpeechAudioBufferRecognitionRequest()
                request.shouldReportPartialResults = true
                if recognizer.supportsOnDeviceRecognition {
                    request.requiresOnDeviceRecognition = true
                }

                inputNode.removeTap(onBus: 0)
                inputNode.installTap(
                    onBus: 0,
                    bufferSize: 1024,
                    format: nil,
                    block: Self.makeTapBlock(for: request)
                )

                engine.prepare()
                try engine.start()

                self.audioEngine = engine
                self.recognitionRequest = request

                onStarted()

                self.recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                    guard let self else { return }
                    let text = result?.bestTranscription.formattedString
                    let isFinal = result?.isFinal ?? false
                    let errorText = error?.localizedDescription

                    self.queue.async {
                        guard self.activeSessionID == sessionID else { return }

                        if let text {
                            if isFinal {
                                self.stopInternal()
                            }
                            onTranscript(text, isFinal)
                            return
                        }

                        if let errorText {
                            self.stopInternal()
                            onError("Voice error: \(errorText)")
                        }
                    }
                }
            } catch {
                self.stopInternal()
                onError("Audio start failed: \(error.localizedDescription)")
            }
        }
    }

    private static func makeTapBlock(
        for request: SFSpeechAudioBufferRecognitionRequest
    ) -> AVAudioNodeTapBlock {
        return { [weak request] buffer, _ in
            request?.append(buffer)
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.stopInternal()
        }
    }

    private func stopInternal() {
        activeSessionID = UUID()

        if let engine = audioEngine {
            if engine.isRunning {
                engine.stop()
            }
            engine.inputNode.removeTap(onBus: 0)
        }
        audioEngine = nil

        recognitionRequest?.endAudio()
        recognitionRequest = nil

        recognitionTask?.cancel()
        recognitionTask = nil

        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

@MainActor
final class VoiceInputManager: ObservableObject {
    @Published var isRecording = false
    @Published var transcript = ""
    @Published var errorMessage: String?

    private let worker = SpeechAudioWorker()
    private var isStarting = false

    func toggleRecording() {
        if isRecording || isStarting {
            stopRecording()
        } else {
            Task { await startRecording() }
        }
    }

    func startRecording() async {
        guard !isRecording, !isStarting else { return }
        isStarting = true
        errorMessage = nil

        let speechStatus = await SpeechAudioWorker.requestSpeechAuthorization()
        guard isStarting else { return }
        guard speechStatus == .authorized else {
            isStarting = false
            errorMessage = "Speech recognition permission is required for voice input."
            return
        }

        let micGranted = await SpeechAudioWorker.requestMicrophonePermission()
        guard isStarting else { return }
        guard micGranted else {
            isStarting = false
            errorMessage = "Microphone permission is required for voice input."
            return
        }

        transcript = ""

        worker.start(
            onStarted: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.isStarting else { return }
                    self.isStarting = false
                    self.isRecording = true
                }
            },
            onTranscript: { [weak self] text, isFinal in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.transcript = text
                    if isFinal {
                        self.isRecording = false
                        self.isStarting = false
                    }
                }
            },
            onError: { [weak self] message in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isStarting = false
                    self.isRecording = false
                    self.errorMessage = message
                }
            }
        )
    }

    func stopRecording() {
        isStarting = false
        isRecording = false
        worker.stop()
    }
}
