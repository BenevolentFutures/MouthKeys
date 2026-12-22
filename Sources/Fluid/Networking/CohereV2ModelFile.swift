import Foundation

#if arch(arm64)
nonisolated enum CohereV2ModelFile {
    static let fileName = "cohere-transcribe-2.0-Q8_0.gguf"
    static let byteCount: Int64 = 2_352_361_856
    private static let revision = "c5ee570b152bafdede71a08da15a10526d889209"
    private static let checksum = "5541edf296d1c2eac72aa299d653ad750dc1161c8986e1a3df560c3f1507d9ca"

    static func isInstalled(in root: URL) -> Bool {
        let file = root.appendingPathComponent(self.fileName)
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]) else {
            return false
        }
        return values.isRegularFile == true && values.fileSize.map(Int64.init) == self.byteCount
    }

    @concurrent static func install(in root: URL, progress: ModelPreparationProgressRelay) async throws -> URL {
        let file = root.appendingPathComponent(self.fileName)
        guard !self.isInstalled(in: root) else { return file }
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)

        progress.report(.preparingDownload)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 30 * 60
        let url = URL(string: "https://huggingface.co/handy-computer/cohere-transcribe-2.0-gguf/resolve/\(self.revision)/\(self.fileName)")!
        let (download, response) = try await ProgressiveFileDownloader.download(from: url, configuration: configuration) { bytes, _ in
            progress.report(.downloading(Double(bytes) / Double(self.byteCount)))
        }
        defer { try? fileManager.removeItem(at: download) }

        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.scheme == "https",
              let size = try download.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              Int64(size) == self.byteCount
        else { throw CohereV2Archive.Failure.invalidResponse }
        progress.report(.optimizing)
        try CohereV2Archive.verify(download, checksum: self.checksum)
        try Task.checkCancellation()

        do {
            if self.isInstalled(in: root) { return file }
            if fileManager.fileExists(atPath: file.path) {
                _ = try fileManager.replaceItemAt(file, withItemAt: download)
            } else {
                try fileManager.moveItem(at: download, to: file)
            }
        } catch {
            guard self.isInstalled(in: root) else { throw error }
        }
        return file
    }

    @concurrent static func remove(from root: URL) async throws {
        let file = root.appendingPathComponent(self.fileName)
        if FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
    }
}
#endif
