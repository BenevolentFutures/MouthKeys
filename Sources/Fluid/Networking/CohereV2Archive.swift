import Foundation

#if arch(arm64)
import CryptoKit
import FluidAudio

nonisolated struct CohereV2Archive: Sendable {
    enum Failure: LocalizedError {
        case invalidResponse
        case checksumMismatch
        case incompleteModel
        case modelNotLoaded

        var errorDescription: String? {
            switch self {
            case .invalidResponse: return "The model server did not return the expected archive."
            case .checksumMismatch: return "The downloaded model failed verification. Please try again."
            case .incompleteModel: return "The Cohere model archive was incomplete."
            case .modelNotLoaded: return "The Cohere model is not loaded."
            }
        }
    }

    static let standard = CohereV2Archive(
        size: "2b",
        byteCount: 1_530_961_920,
        checksum: "f65ac98925914f3d1a0a9ac67a7862a702a286fae9ba9176a8cf5789d6ee9dda"
    )
    static let nano = CohereV2Archive(
        size: "nano",
        byteCount: 402_995_200,
        checksum: "035235ff44cb9bf84428615c3f1a836b62dd7458eff810bb499cce273963b8e3"
    )

    static var cacheRoot: URL {
        URL.applicationSupportDirectory
            .appendingPathComponent(AppStorageLocation.folderName, isDirectory: true)
            .appendingPathComponent("VoiceModels", isDirectory: true)
    }

    let size: String
    let byteCount: Int64
    private let checksum: String
    private static let revisionFile = ".mouthkeys-archive-sha256"

    private var folderName: String { "cohere-asr-v2-\(self.size)-coreml" }

    func isInstalled(in root: URL) -> Bool {
        let directory = root.appendingPathComponent(self.folderName, isDirectory: true)
        let stamp = directory.appendingPathComponent(Self.revisionFile)
        return (try? String(contentsOf: stamp, encoding: .utf8)) == self.checksum
            && self.artifactsAreComplete(at: directory)
    }

    @concurrent func install(in root: URL, progress: ModelPreparationProgressRelay) async throws -> URL {
        let target = root.appendingPathComponent(self.folderName, isDirectory: true)
        guard !self.isInstalled(in: root) else { return target }

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        let stage = root.appendingPathComponent(".cohere-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fileManager.removeItem(at: stage) }

        progress.report(.preparingDownload)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 30 * 60
        guard let url = URL(string: "https://models.fluidvoice.com/cohere/v2/\(self.folderName).tar")
        else { throw Failure.invalidResponse }
        let (archive, response) = try await ProgressiveFileDownloader.download(from: url, configuration: configuration) { bytes, _ in
            progress.report(.downloading(Double(bytes) / Double(self.byteCount)))
        }
        defer { try? fileManager.removeItem(at: archive) }

        let attributes = try fileManager.attributesOfItem(atPath: archive.path)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.scheme == "https",
              (attributes[.size] as? NSNumber)?.int64Value == self.byteCount
        else { throw Failure.invalidResponse }

        progress.report(.optimizing)
        try self.verify(archive)
        try Task.checkCancellation()

        // Only pass the exact verified archive to the system tar. Extract in private
        // staging and publish the directory only after its manifest and files check out.
        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        tar.arguments = ["-xf", archive.path, "-C", stage.path]
        try tar.run()
        tar.waitUntilExit()
        guard tar.terminationStatus == 0 else { throw Failure.incompleteModel }
        let extracted = stage.appendingPathComponent(self.folderName, isDirectory: true)
        guard self.artifactsAreComplete(at: extracted) else { throw Failure.incompleteModel }

        try self.checksum.write(
            to: extracted.appendingPathComponent(Self.revisionFile), atomically: true, encoding: .utf8
        )
        try Task.checkCancellation()

        do {
            if self.isInstalled(in: root) { return target }
            if fileManager.fileExists(atPath: target.path) {
                _ = try fileManager.replaceItemAt(target, withItemAt: extracted)
            } else {
                try fileManager.moveItem(at: extracted, to: target)
            }
        } catch {
            guard self.isInstalled(in: root) else { throw error }
        }

        return target
    }

    @concurrent func remove(from root: URL) async throws {
        let directory = root.appendingPathComponent(self.folderName, isDirectory: true)
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    private func artifactsAreComplete(at directory: URL) -> Bool {
        guard let manifest = try? CohereV2Manifest.load(from: directory),
              manifest.size == self.size,
              manifest.sampleRate == 16_000,
              !manifest.files.modelFiles.isEmpty
        else { return false }

        return CohereV2Models.requiredFiles(for: manifest).allSatisfy { entry in
            guard !entry.isEmpty, entry != ".", entry != "..", !entry.contains("/") else { return false }
            let artifact = directory.appendingPathComponent(entry)
            return HuggingFaceModelDownloader.artifactIsComplete(at: artifact, isDirectory: artifact.pathExtension == "mlmodelc")
        }
    }

    private func verify(_ archive: URL) throws {
        let file = try FileHandle(forReadingFrom: archive)
        defer { try? file.close() }
        var hash = SHA256()
        while let bytes = try file.read(upToCount: 1_048_576), !bytes.isEmpty {
            try Task.checkCancellation()
            hash.update(data: bytes)
        }
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest == self.checksum else { throw Failure.checksumMismatch }
    }
}
#endif
