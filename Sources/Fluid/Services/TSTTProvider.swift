import Foundation

final class TSTTProvider: TranscriptionProvider {
    static let setupURL = URL(string: "https://tstt.spelabs.ai/?mode=local")!
    private static let installDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".tstt", isDirectory: true)
    private static let executable = installDirectory.appendingPathComponent("bin/tstt")

    let model: SettingsStore.SpeechModel
    var name: String { self.model.displayName }
    var isAvailable: Bool { Self.isInstalled(model: self.model) }
    var isReady: Bool { self.server?.isRunning == true }
    var shouldClearCacheAfterCancellation: Bool { false }

    private var server: TSTTServer?
    private weak var activeSession: TSTTLiveSession?

    init(model: SettingsStore.SpeechModel) {
        self.model = model
    }

    private static func modelFile(for model: SettingsStore.SpeechModel) -> URL? {
        let filename: String
        switch model {
        case .tsttTiny: filename = "tiny.q8.tstt"
        case .tsttParakeetAccurate: filename = "accurate.q8.tstt"
        case .tsttCohereNano: filename = "cohere_nano.q8.tstt"
        default: return nil
        }
        return Self.installDirectory.appendingPathComponent("models", isDirectory: true).appendingPathComponent(filename)
    }

    static func isInstalled(model: SettingsStore.SpeechModel) -> Bool {
        guard let file = Self.modelFile(for: model) else { return false }
        return FileManager.default.isExecutableFile(atPath: Self.executable.path)
            && FileManager.default.isReadableFile(atPath: file.path)
    }

    func modelsExistOnDisk() -> Bool { self.isAvailable }

    func prepare(progressHandler: ((ModelPreparationProgress) -> Void)?) async throws {
        guard !self.isReady else { return }
        guard let file = Self.modelFile(for: self.model), self.isAvailable else {
            throw TSTTError.missingInstallation(self.name)
        }
        progressHandler?(.loading)
        self.server = try await TSTTServer.start(
            executable: Self.executable,
            model: file,
            autoDetectLanguage: self.model == .tsttCohereNano
        )
    }

    func openSession() throws -> TSTTLiveSession {
        guard let server = self.server, server.isRunning else { throw TSTTError.helperUnavailable }
        guard self.activeSession?.isOpen != true else { throw TSTTError.busy }
        let session = TSTTLiveSession(socket: server.makeSocket())
        self.activeSession = session
        return session
    }

    func transcribe(_ samples: [Float]) async throws -> ASRTranscriptionResult {
        guard !samples.isEmpty else { return ASRTranscriptionResult(text: "", confidence: 0) }
        try await self.prepare(progressHandler: nil)
        let session = try self.openSession()
        defer { session.close() }
        return try await session.finish(samples)
    }
}

private nonisolated enum TSTTError: LocalizedError {
    case missingInstallation(String)
    case helperUnavailable
    case busy
    case invalidResponse
    case server(String)

    var errorDescription: String? {
        switch self {
        case let .missingInstallation(name):
            return "Install the TSTT local app and its \(name) model, then activate it in Voice Engine."
        case .helperUnavailable:
            return "The local TSTT helper could not start. Check that TSTT is up to date and try again."
        case .busy:
            return "TSTT is finishing another transcription. Try again in a moment."
        case .invalidResponse:
            return "The local TSTT helper returned an unexpected response."
        case let .server(message):
            return message
        }
    }
}

/// Start our own helper on an OS-assigned loopback port. It holds the model
/// warm while selected and never shares a session with the TSTT web demo.
private final class TSTTServer {
    private let process: Process
    private let url: URL
    private let transport: URLSession

    var isRunning: Bool { self.process.isRunning }

    private init(process: Process, url: URL) {
        self.process = process
        self.url = url
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        self.transport = URLSession(configuration: configuration, delegate: TSTTNoRedirects(), delegateQueue: nil)
    }

    deinit {
        self.transport.invalidateAndCancel()
        if self.process.isRunning { self.process.terminate() }
    }

    func makeSocket() -> URLSessionWebSocketTask {
        self.transport.webSocketTask(with: self.url)
    }

    static func start(executable: URL, model: URL, autoDetectLanguage: Bool) async throws -> TSTTServer {
        let process = Process()
        process.executableURL = executable
        process.arguments = ["serve", "--port", "0", "--model", model.path, "--quiet"]
        if autoDetectLanguage { process.arguments?.append(contentsOf: ["--lang", "auto"]) }
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output

        let (chunks, continuation) = AsyncStream.makeStream(of: Data.self)
        let reader = output.fileHandleForReading
        reader.readabilityHandler = { handle in
            let bytes = handle.availableData
            if bytes.isEmpty {
                continuation.finish()
            } else {
                continuation.yield(bytes)
            }
        }
        defer {
            reader.readabilityHandler = nil
            continuation.finish()
        }

        try process.run()
        do {
            let port = try await withTaskCancellationHandler {
                try await DeadlineRace.run(deadlineNanoseconds: 5_000_000_000) {
                    try await Self.readPort(from: chunks)
                }
            } onCancel: {
                continuation.finish()
            }
            try Task.checkCancellation()
            let url = URL(string: "ws://127.0.0.1:\(port)/ws")!
            return TSTTServer(process: process, url: url)
        } catch {
            if process.isRunning { process.terminate() }
            try Task.checkCancellation()
            throw TSTTError.helperUnavailable
        }
    }

    private static func readPort(from chunks: AsyncStream<Data>) async throws -> UInt16 {
        var output = Data()
        for await chunk in chunks {
            output.append(chunk)
            if let endOfLine = output.firstIndex(of: 10) {
                let line = String(decoding: output[..<endOfLine], as: UTF8.self)
                if let marker = line.range(of: "listening on http://127.0.0.1:"),
                   let port = UInt16(line[marker.upperBound...].prefix(while: { $0.isASCII && $0.isNumber })),
                   port > 0
                {
                    return port
                }
                break
            }
            if output.count > 4096 { break }
        }
        throw TSTTError.helperUnavailable
    }
}

private final nonisolated class TSTTNoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

final class TSTTLiveSession {
    private struct Event: Decodable {
        let type: String
        let server: String?
        let seg: Int?
        let text: String?
        let message: String?
    }

    private let socket: URLSessionWebSocketTask
    private let ready: Task<Void, Error>
    private var receiver: Task<String, Error>?
    private var finals: [String] = []
    private var partial = ""
    private var finalizedSegment = -1
    private(set) var sentSampleCount = 0
    private(set) var hasNewPreview = false
    private(set) var isOpen = true

    var preview: String {
        (self.finals + [self.partial]).filter { !$0.isEmpty }.joined(separator: " ")
    }

    init(socket: URLSessionWebSocketTask) {
        self.socket = socket
        socket.resume()
        let ready = Task {
            let hello = try await Self.receive(from: socket)
            guard hello.type == "hello", hello.server == "tstt serve" else { throw TSTTError.invalidResponse }
            try await socket.send(.string(#"{"type":"start"}"#))
            let reply = try await Self.receive(from: socket)
            guard reply.type == "ready" else { throw TSTTError.invalidResponse }
        }
        self.ready = ready
        self.receiver = Task { [weak self] in
            try await ready.value
            while !Task.isCancelled {
                let event = try await Self.receive(from: socket)
                guard let self else { throw CancellationError() }
                switch event.type {
                case "partial":
                    if let segment = event.seg, segment > self.finalizedSegment {
                        self.partial = event.text ?? ""
                        self.hasNewPreview = true
                    }
                case "final":
                    if let segment = event.seg, segment > self.finalizedSegment {
                        self.finalizedSegment = segment
                        self.partial = ""
                        if let text = event.text, !text.isEmpty { self.finals.append(text) }
                        self.hasNewPreview = true
                    }
                case "stopped":
                    return self.finals.joined(separator: " ")
                default:
                    continue
                }
            }
            throw CancellationError()
        }
    }

    deinit { self.socket.cancel(with: .goingAway, reason: nil) }

    func takePreview() -> String {
        guard self.hasNewPreview else { return "" }
        self.hasNewPreview = false
        return self.preview
    }

    func append(_ samples: [Float]) async throws {
        do {
            try await DeadlineRace.run(deadlineNanoseconds: 2_000_000_000) {
                try await self.sendAudio(samples[...])
            }
            try Task.checkCancellation()
        } catch {
            self.close()
            throw error
        }
    }

    func finish(_ samples: [Float]) async throws -> ASRTranscriptionResult {
        guard self.isOpen, self.sentSampleCount <= samples.count else { throw TSTTError.invalidResponse }
        defer { self.close() }
        let text = try await DeadlineRace.run(deadlineNanoseconds: 10_000_000_000) {
            try await self.sendAudio(samples[self.sentSampleCount...])
            try await self.socket.send(.string(#"{"type":"stop"}"#))
            guard let receiver = self.receiver else { throw TSTTError.invalidResponse }
            return try await receiver.value
        }
        try Task.checkCancellation()
        return ASRTranscriptionResult(text: text)
    }

    func close() {
        guard self.isOpen else { return }
        self.isOpen = false
        self.socket.cancel(with: .goingAway, reason: nil)
        self.ready.cancel()
        self.receiver?.cancel()
    }

    private func sendAudio(_ samples: ArraySlice<Float>) async throws {
        try await self.ready.value
        var start = samples.startIndex
        while start < samples.endIndex {
            guard self.isOpen else { throw CancellationError() }
            let end = min(start + 64_000, samples.endIndex)
            // Supported Mac CPUs are little-endian, matching tstt's Float32 wire format.
            let frame = samples[start..<end].withUnsafeBytes { Data($0) }
            try await self.socket.send(.data(frame))
            self.sentSampleCount += end - start
            start = end
        }
    }

    private static func receive(from socket: URLSessionWebSocketTask) async throws -> Event {
        guard case let .string(text) = try await socket.receive() else { throw TSTTError.invalidResponse }
        let event = try JSONDecoder().decode(Event.self, from: Data(text.utf8))
        if event.type == "error" { throw TSTTError.server(event.message ?? "The local TSTT helper failed.") }
        return event
    }
}
