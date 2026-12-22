import Foundation

#if arch(arm64)
import CoreML
import FluidAudio
import Metal

final class CohereV2Provider: TranscriptionProvider {
    // The 2B Core ML encoder returns empty transcripts on the M1 GPU.
    // Run the model on the CPU on that generation.
    static let standardUsesCPU = MTLCreateSystemDefaultDevice()?.supportsFamily(.apple8) != true

    var name: String { self.model.displayName }
    var isAvailable: Bool { true }
    var isReady: Bool { self.manager != nil }
    var prefersNativeFileTranscription: Bool { true }
    var shouldClearCacheAfterCancellation: Bool { false }

    private let model: SettingsStore.SpeechModel
    private let archive: CohereV2Archive
    private let cacheRoot: URL
    private var manager: CohereV2AsrManager?

    init(model: SettingsStore.SpeechModel, cacheRoot: URL = CohereV2Archive.cacheRoot) {
        self.model = model
        self.archive = model == .cohereTranscribe2Nano ? .nano : .standard
        self.cacheRoot = cacheRoot
    }

    func prepare(progressHandler: ((ModelPreparationProgress) -> Void)? = nil) async throws {
        try Task.checkCancellation()
        guard self.manager == nil else { return }

        let progress = ModelPreparationProgressRelay(progressHandler)
        let directory = try await self.archive.install(in: self.cacheRoot, progress: progress)
        progress.report(.loading)
        let manager = CohereV2AsrManager()
        let computeUnits: CohereV2ComputeUnits? = self.model == .cohereTranscribe2 && Self.standardUsesCPU
            ? CohereV2ComputeUnits(uniform: .cpuOnly)
            : nil
        try await manager.loadModels(from: directory, computeUnits: computeUnits)
        try Task.checkCancellation()
        self.manager = manager
    }

    func transcribe(_ samples: [Float]) async throws -> ASRTranscriptionResult {
        guard !samples.isEmpty else { return ASRTranscriptionResult(text: "") }
        let result = try await self.loadedManager().transcribe(audioSamples: samples, language: "auto")
        return ASRTranscriptionResult(text: result.text)
    }

    func transcribeStreaming(_ samples: [Float]) async throws -> ASRTranscriptionResult {
        guard !samples.isEmpty else { return ASRTranscriptionResult(text: "") }
        // Keep each preview to a recent window. The final pass uses the whole recording.
        let recentSamples = Array(samples.suffix(12 * 16_000))
        let result = try await self.loadedManager().transcribeWindow(
            samples: recentSamples, language: "auto", timed: false
        )
        return ASRTranscriptionResult(text: result.text)
    }

    func transcribeFile(at fileURL: URL) async throws -> ASRTranscriptionResult {
        let result = try await self.loadedManager().transcribe(audioFileAt: fileURL, language: "auto")
        return ASRTranscriptionResult(text: result.text)
    }

    func modelsExistOnDisk() -> Bool {
        self.archive.isInstalled(in: self.cacheRoot)
    }

    func clearCache() async throws {
        let manager = self.manager
        self.manager = nil
        await manager?.unload()
        try await self.archive.remove(from: self.cacheRoot)
    }

    private func loadedManager() throws -> CohereV2AsrManager {
        guard let manager = self.manager else { throw CohereV2Archive.Failure.modelNotLoaded }
        return manager
    }
}
#endif
