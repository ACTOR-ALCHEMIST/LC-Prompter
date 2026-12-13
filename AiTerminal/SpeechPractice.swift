#if os(macOS)
import Foundation

@MainActor protocol SpeechSession: AnyObject {
    var interpreter: VoiceInterpreter { get }
    var ready: Bool { get }
    var onStatus: ((String?) -> Void)? { get set }
    func start(settings: ProviderPreferences)
    func stop()
}

/// One explicitly enabled recording session. No connections exist while idle.
final class SpeechPractice: SpeechSession {
    private let input = SystemAudioCapture()
    private let stream = BailianStream()
    let interpreter: VoiceInterpreter
    private var starting: Task<Void, Never>?
    private(set) var ready = false
    var onStatus: ((String?) -> Void)?

    init(history: QuestionHistory, client: VisionClient, settings: ProviderPreferences) throws {
        guard !settings.bailianKey.isEmpty && !settings.key.isEmpty else {
            throw PromptError("请在偏好设置中填写百炼和解题模型的 API Key。")
        }
        interpreter = try VoiceInterpreter(history: history, client: client, settings: settings)
    }

    func start(settings: ProviderPreferences) {
        starting = Task { [weak self] in
            guard let self else { return }
            let failure: @MainActor (String) -> Void = { [weak self] error in self?.onStatus?(error) }
            do {
                try await self.input.start(onPCM: { [weak self] bytes in
                    guard let self, self.ready else { return }
                    self.interpreter.append(bytes)
                    self.stream.send(bytes)
                }, onFailure: failure)
                try Task.checkCancellation()
                try await self.stream.start(apiKey: settings.bailianKey, workspaceID: settings.workspaceID,
                                            onText: { [weak self] id, text, final in
                    self?.interpreter.receive(id: id, text: text, final: final)
                }, onFailure: failure)
                try Task.checkCancellation()
                self.ready = true
                self.onStatus?(nil)
            } catch {
                if !Task.isCancelled { failure(error.localizedDescription) }
            }
        }
    }

    func stop() {
        onStatus = nil
        ready = false
        starting?.cancel()
        starting = nil
        stream.stop()
        interpreter.stop()
        input.stop()
    }
}
#endif
