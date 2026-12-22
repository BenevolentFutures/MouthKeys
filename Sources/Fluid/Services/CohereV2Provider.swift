import Foundation

#if arch(arm64)
import FluidAudio
import MouthKeysTranscribeRuntime

final class CohereV2Provider: TranscriptionProvider {
    private enum Engine {
        case metal(NativeTranscriptionSession)
        case coreML(CohereV2AsrManager)
    }

    var name: String { self.model.displayName }
    var isAvailable: Bool { self.model == .cohereTranscribe2Nano || NativeTranscriptionSession.isAvailable(.metal) }
    var isReady: Bool { self.engine != nil }
    var prefersNativeFileTranscription: Bool { true }
    var shouldClearCacheAfterCancellation: Bool { false }

    private let model: SettingsStore.SpeechModel
    private let cacheRoot: URL
    private var engine: Engine?

    init(model: SettingsStore.SpeechModel, cacheRoot: URL = CohereV2Archive.cacheRoot) {
        self.model = model
        self.cacheRoot = cacheRoot
    }

    func prepare(progressHandler: ((ModelPreparationProgress) -> Void)? = nil) async throws {
        try Task.checkCancellation()
        guard self.engine == nil else { return }

        let progress = ModelPreparationProgressRelay(progressHandler)
        let engine: Engine
        if self.model == .cohereTranscribe2Nano {
            let directory = try await CohereV2Archive.nano.install(in: self.cacheRoot, progress: progress)
            progress.report(.loading)
            let manager = CohereV2AsrManager()
            try await manager.loadModels(from: directory)
            engine = .coreML(manager)
        } else {
            let file = try await CohereV2ModelFile.install(in: self.cacheRoot, progress: progress)
            progress.report(.loading)
            engine = .metal(try await NativeTranscriptionSession.load(path: file.path, backend: .metal))
        }
        try Task.checkCancellation()
        self.engine = engine
    }

    func transcribe(_ samples: [Float]) async throws -> ASRTranscriptionResult {
        try await self.transcribe(samples, preview: false)
    }

    func transcribeStreaming(_ samples: [Float]) async throws -> ASRTranscriptionResult {
        // Preview recent speech. The final pass uses the whole recording.
        try await self.transcribe(Array(samples.suffix(12 * 16_000)), preview: true)
    }

    private func transcribe(_ samples: [Float], preview: Bool) async throws -> ASRTranscriptionResult {
        guard !samples.isEmpty else { return ASRTranscriptionResult(text: "") }
        let text: String
        switch try self.loadedEngine() {
        case .metal(let session):
            text = try await session.transcribe(samples)
        case .coreML(let manager):
            if preview {
                text = try await manager.transcribeWindow(samples: samples, language: "auto", timed: false).text
            } else {
                text = try await manager.transcribe(audioSamples: samples, language: "auto").text
            }
        }
        return ASRTranscriptionResult(text: text)
    }

    func transcribeFile(at fileURL: URL) async throws -> ASRTranscriptionResult {
        let text: String
        switch try self.loadedEngine() {
        case .metal(let session):
            text = try await session.transcribe(Self.loadSamples(at: fileURL))
        case .coreML(let manager):
            text = try await manager.transcribe(audioFileAt: fileURL, language: "auto").text
        }
        return ASRTranscriptionResult(text: text)
    }

    @concurrent private static func loadSamples(at fileURL: URL) async throws -> [Float] {
        try AudioConverter().resampleAudioFile(fileURL)
    }

    static func modelsExistOnDisk(_ model: SettingsStore.SpeechModel, in root: URL = CohereV2Archive.cacheRoot) -> Bool {
        model == .cohereTranscribe2Nano ? CohereV2Archive.nano.isInstalled(in: root) : CohereV2ModelFile.isInstalled(in: root)
    }

    func modelsExistOnDisk() -> Bool {
        Self.modelsExistOnDisk(self.model, in: self.cacheRoot)
    }

    func clearCache() async throws {
        let engine = self.engine
        self.engine = nil
        if case .coreML(let manager) = engine {
            await manager.unload()
        }
        if self.model == .cohereTranscribe2Nano {
            try await CohereV2Archive.nano.remove(from: self.cacheRoot)
        } else {
            try await CohereV2ModelFile.remove(from: self.cacheRoot)
        }
    }

    private func loadedEngine() throws -> Engine {
        guard let engine = self.engine else { throw CohereV2Archive.Failure.modelNotLoaded }
        return engine
    }
}
#endif
