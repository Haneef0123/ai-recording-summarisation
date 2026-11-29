import Foundation

final class Whisper {
    // shortcut: absolute model path, make it configurable if the repo moves
    private let model = NSHomeDirectory()
        + "/Documents/work_folder/huddle-helper/models/ggml-large-v3-turbo-q5_0.bin"
    private let base = URL(string: "http://127.0.0.1:8179")!
    private var server: Process?  // a Process launches only once, so every start() makes a new one
    private let hallucinations: Set<String> = ["[blank_audio]", "thank you.", "(silence)"]

    func start() async throws {
        // a crashed run can leave its server holding the port; kill only a whisper-server listening there
        for pid in (try? Self.output("/usr/sbin/lsof", ["-nP", "-t", "-iTCP:8179", "-sTCP:LISTEN"]))?
            .split(separator: "\n") ?? [] {
            let exe = try? Self.output("/bin/ps", ["-p", String(pid), "-o", "comm="])
            guard let exe, URL(fileURLWithPath: exe).lastPathComponent == "whisper-server",
                  let pid = Int32(pid) else { continue }
            kill(pid, SIGTERM)
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/whisper-server")
        server.arguments = ["-m", model, "--host", "127.0.0.1", "--port", "8179", "-l", "en"]
        server.standardOutput = FileHandle.nullDevice
        server.standardError = FileHandle.nullDevice
        try server.run()
        self.server = server
        for _ in 0..<150 {  // model load takes a few seconds
            guard server.isRunning else { throw URLError(.cannotConnectToHost) }
            if (try? await URLSession.shared.data(from: base)) != nil { return }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        stop()
        throw URLError(.timedOut)
    }

    private static func output(_ exe: String, _ args: [String]) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        try p.run()
        return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func stop() {
        if server?.isRunning == true { server?.terminate() }
        server = nil
    }

    /// Returns nil for text without letters and the usual silence hallucinations.
    func transcribe(_ wav: Data) async throws -> String? {
        let boundary = UUID().uuidString
        var body = Data()
        func part(_ header: String, _ content: Data) {
            body.append(Data("--\(boundary)\r\n\(header)\r\n\r\n".utf8))
            body.append(content)
            body.append(Data("\r\n".utf8))
        }
        part("Content-Disposition: form-data; name=\"file\"; filename=\"chunk.wav\"\r\nContent-Type: audio/wav", wav)
        part("Content-Disposition: form-data; name=\"response_format\"", Data("json".utf8))
        body.append(Data("--\(boundary)--\r\n".utf8))

        var req = URLRequest(url: base.appendingPathComponent("inference"))
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        let (data, _) = try await URLSession.shared.upload(for: req, from: body)
        struct Reply: Decodable { let text: String }
        let text = try JSONDecoder().decode(Reply.self, from: data).text
            .split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        // noise comes out as "-" or "100%."; real speech has letters
        let junk = !text.contains(where: \.isLetter) || hallucinations.contains(text.lowercased())
        return junk ? nil : text
    }
}
