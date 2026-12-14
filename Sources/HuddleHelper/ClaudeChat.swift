import Foundation

enum ChatError: LocalizedError {
    case dead, timeout, claude(String)
    var errorDescription: String? {
        switch self {
        case .dead: "the Claude process is not running"
        case .timeout: "Claude did not answer in time"
        case .claude(let message): message
        }
    }
}

/// One long-running `claude -p` process that keeps the conversation between questions, so each answer
/// skips the ~3 s start-up of a fresh process. Questions run one at a time, in the order they were asked.
@MainActor
final class ClaudeChat {
    private let process = Process()
    private let input = Pipe()
    private var pending: CheckedContinuation<String, Error>?
    private var timeoutTask: Task<Void, Never>?
    private var chain: Task<Void, Never>?
    private let timeout: Double
    private(set) var alive = false
    private(set) var turns = 0

    /// `arguments` must make the executable read stream-json messages on stdin and print stream-json events.
    init(executable: String, arguments: [String], cwd: String, environment: [String: String], timeout: Double = 30) {
        self.timeout = timeout
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: cwd)
        process.environment = environment
        process.standardInput = input
    }

    func start() throws {
        let (out, err) = (Pipe(), Pipe())
        process.standardOutput = out
        process.standardError = err
        try process.run()
        alive = true
        // Each pipe is read on a thread of its own. Foundation's `bytes.lines` reads every pipe in the process on one
        // shared queue, one blocking read at a time, so a chat that is waiting would starve every other chat.
        let errHandle = err.fileHandleForReading
        Thread.detachNewThread { _ = try? errHandle.readToEnd() }  // drained so a full pipe can never block the process
        let outHandle = out.fileHandleForReading
        Thread.detachNewThread { [weak self] in
            var buffer = Data()
            while true {
                let chunk = outHandle.availableData  // waits for data; empty means the process closed its output
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let end = buffer.firstIndex(of: 0x0A) {
                    let line = String(decoding: buffer[buffer.startIndex..<end], as: UTF8.self)
                    buffer.removeSubrange(buffer.startIndex...end)
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.handle(line) } }  // in order, on the main actor
                }
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.died() } }
        }
    }

    func stop() {
        alive = false
        timeoutTask?.cancel()
        try? input.fileHandleForWriting.close()  // `claude -p` exits when its input closes
        if process.isRunning { process.terminate() }
        complete(.failure(ChatError.dead))
    }

    /// A throwaway first turn, so the cold start is over before the first real question.
    func warmUp() async { _ = try? await ask("Reply with just OK.") }

    /// Sends one user message (with PNG screenshots, in order, if given) and returns the reply once Claude has finished it.
    func ask(_ prompt: String, images: [Data] = []) async throws -> String {
        let previous = chain
        let work = Task { @MainActor in
            _ = await previous?.value
            return try await self.send(prompt, images: images)
        }
        chain = Task { _ = try? await work.value }
        return try await work.value
    }

    private func send(_ prompt: String, images: [Data]) async throws -> String {
        guard alive else { throw ChatError.dead }
        turns += 1
        return try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            let content: Any = images.isEmpty ? prompt
                : images.map { ["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": $0.base64EncodedString()]] as [String: Any] }
                    + [["type": "text", "text": prompt]]
            let message: [String: Any] = ["type": "user", "message": ["role": "user", "content": content]]
            do {
                let data = try JSONSerialization.data(withJSONObject: message) + Data("\n".utf8)
                try input.fileHandleForWriting.write(contentsOf: data)
            } catch { complete(.failure(error)); return }
            timeoutTask = Task { @MainActor [weak self, timeout] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.complete(.failure(ChatError.timeout))
                self?.stop()  // a late reply would answer the wrong question, so the process goes
            }
        }
    }

    private func handle(_ line: String) {
        guard let data = line.data(using: .utf8),
              let event = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              event["type"] as? String == "result" else { return }
        let text = event["result"] as? String ?? ""
        complete(event["is_error"] as? Bool == true ? .failure(ChatError.claude(text)) : .success(text))
    }

    private func died() {
        alive = false
        complete(.failure(ChatError.dead))
    }

    private func complete(_ result: Result<String, Error>) {
        timeoutTask?.cancel()
        guard let continuation = pending else { return }
        pending = nil
        continuation.resume(with: result)
    }
}
