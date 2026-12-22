import CTranscribe
import Foundation

/// Owns one loaded model and serializes access to its native decoding session.
public final class NativeTranscriptionSession: @unchecked Sendable {
    public enum Backend: Sendable {
        case cpu
        case metal

        fileprivate var nativeValue: transcribe_backend_request {
            switch self {
            case .cpu: TRANSCRIBE_BACKEND_CPU
            case .metal: TRANSCRIBE_BACKEND_METAL
            }
        }
    }

    private static let initialization = Result {
        try NativeTranscriptionSession.check(transcribe_init_backends_default(), operation: "Initialize transcription")
    }

    public static func isAvailable(_ backend: Backend) -> Bool {
        guard case .success = Self.initialization else { return false }
        return transcribe_backend_available(backend.nativeValue)
    }

    private let model: OpaquePointer
    private let session: OpaquePointer
    private let queue = DispatchQueue(label: "com.stage11.mouthkeys.native-transcription", qos: .userInitiated)

    public let backendName: String
    public let architecture: String

    public static func load(path: String, backend: Backend) async throws -> NativeTranscriptionSession {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try Self(path: path, backend: backend) })
            }
        }
    }

    private init(path: String, backend: Backend) throws {
        try Self.initialization.get()
        var parameters = transcribe_model_load_params()
        transcribe_model_load_params_init(&parameters)
        parameters.backend = backend.nativeValue
        var loadedModel: OpaquePointer?
        try Self.check(transcribe_model_load_file(path, &parameters, &loadedModel), operation: "Load model")
        guard let loadedModel else { throw CocoaError(.fileReadCorruptFile) }

        do {
            var loadedSession: OpaquePointer?
            try Self.check(transcribe_session_init(loadedModel, nil, &loadedSession), operation: "Open transcription session")
            guard let loadedSession else { throw CocoaError(.fileReadUnknown) }
            self.session = loadedSession
        } catch {
            transcribe_model_free(loadedModel)
            throw error
        }
        self.model = loadedModel
        self.backendName = String(cString: transcribe_model_backend(loadedModel))
        self.architecture = String(cString: transcribe_model_arch_string(loadedModel))
    }

    deinit {
        transcribe_session_free(self.session)
        transcribe_model_free(self.model)
    }

    public func transcribe(_ samples: [Float], segmentTimestamps: Bool = false) async throws -> String {
        guard !samples.isEmpty else { return "" }
        guard let count = Int32(exactly: samples.count) else { throw CocoaError(.fileReadTooLarge) }
        let cancellation = Cancellation()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.queue.async {
                    continuation.resume(with: Result {
                        if cancellation.isCancelled { throw CancellationError() }
                        return try self.run(samples, count: count, segmentTimestamps: segmentTimestamps, cancellation: cancellation)
                    })
                }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }

    private func run(
        _ samples: [Float],
        count: Int32,
        segmentTimestamps: Bool,
        cancellation: Cancellation
    ) throws -> String {
        var options = transcribe_run_params()
        transcribe_run_params_init(&options)
        options.timestamps = segmentTimestamps ? TRANSCRIBE_TIMESTAMPS_SEGMENT : TRANSCRIBE_TIMESTAMPS_NONE
        transcribe_set_abort_callback(self.session, { context in
            guard let context else { return false }
            return Unmanaged<Cancellation>.fromOpaque(context).takeUnretainedValue().isCancelled
        }, Unmanaged.passUnretained(cancellation).toOpaque())
        defer { transcribe_set_abort_callback(self.session, nil, nil) }

        let status = samples.withUnsafeBufferPointer { buffer in
            transcribe_run(self.session, buffer.baseAddress, count, &options)
        }
        if status == TRANSCRIBE_ERR_ABORTED || cancellation.isCancelled { throw CancellationError() }
        try Self.check(status, operation: "Transcribe audio")
        guard let text = transcribe_full_text(self.session) else { return "" }
        return String(cString: text)
    }

    private static func check(_ status: transcribe_status, operation: String) throws {
        guard status == TRANSCRIBE_OK else {
            let code = Int32(bitPattern: status.rawValue)
            let message = String(cString: transcribe_status_string(code))
            throw NSError(
                domain: "MouthKeysTranscribeRuntime",
                code: Int(code),
                userInfo: [NSLocalizedDescriptionKey: "\(operation): \(message)"]
            )
        }
    }

    private final class Cancellation: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false

        var isCancelled: Bool {
            self.lock.withLock { self.cancelled }
        }

        func cancel() {
            self.lock.withLock { self.cancelled = true }
        }
    }
}
