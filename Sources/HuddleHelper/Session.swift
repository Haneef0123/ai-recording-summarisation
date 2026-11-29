import Foundation
import Observation

enum Speaker: String { case them = "Them", me = "Me" }

struct Line: Identifiable {
    let id = UUID()
    let start: Date
    let speaker: Speaker
    let text: String
}

struct Explanation {
    let time: Date
    let question: String
    let answer: String
}

/// The transcript, plus the capture -> whisper pipeline that fills it.
@MainActor @Observable
final class Session {
    private(set) var lines: [Line] = []
    var running = false  // relaxed for the snapshot test (state b)
    private(set) var explanations: [Explanation] = []
    var answer = ""  // latest explanation, shown in the panel; relaxed for the snapshot test
    private(set) var explaining = false
    private(set) var summarizing = false
    var notesURL: URL?  // relaxed for the snapshot test (state c)
    var question = ""  // lives here so the global shortcut can read it
    @ObservationIgnored private var startedAt = Date()
    @ObservationIgnored var onLine: ((Line) -> Void)?
    @ObservationIgnored private let whisper = Whisper()
    @ObservationIgnored private var capture: AudioCapture?
    @ObservationIgnored private var inflight: [Task<Void, Never>] = []

    func start() async {
        guard !running else { return }
        running = true
        (lines, explanations, answer, notesURL, startedAt) = ([], [], "", nil, Date())
        do { try await whisper.start() } catch {
            fputs("whisper-server failed: \(error)\n", stderr)
            running = false
            return
        }
        capture = AudioCapture { [weak self] speaker, chunk in
            Task { @MainActor in self?.transcribe(speaker, chunk) }
        }
        await capture?.start()
    }

    func stop() async {
        guard running else { return }
        capture?.stop()  // flushes the last partial chunks into inflight
        capture = nil
        await Task.yield()
        for t in inflight { await t.value }
        inflight = []
        whisper.stop()
        running = false
    }

    func toggle() async {
        if running { await stop(); await finish() } else { await start() }
    }

    /// Headless test input: `Them: ...` / `Me: ...` lines, one second apart from now.
    func load(transcriptFile path: String) throws {
        startedAt = Date()
        let rows = try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n")
        lines = rows.enumerated().compactMap { i, row in
            let parts = row.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, let who = Speaker(rawValue: String(parts[0])) else { return nil }
            return Line(start: startedAt.addingTimeInterval(Double(i)), speaker: who,
                        text: parts[1].trimmingCharacters(in: .whitespaces))
        }
    }

    func explain() async {
        guard !explaining else { return }
        guard !lines.isEmpty else { answer = "Nothing transcribed yet."; return }
        let q = question.trimmingCharacters(in: .whitespaces)
        question = ""
        explaining = true
        defer { explaining = false }
        let ask = q.isEmpty ? "Explain what was said in the last minute or so." : "Answer this question: \(q)"
        do { answer = try await Claude.run("\(Claude.explain)\n\(ask)\n\nCall so far:\n\(Notes.transcript(lines))") }
        catch { answer = "Claude failed: \(error.localizedDescription)" }
        explanations.append(Explanation(time: Date(), question: q, answer: answer))
    }

    /// Summarises the call and writes the notes file; a failed summary is noted in the file.
    func finish() async {
        summarizing = true
        defer { summarizing = false }
        var summary = "No speech was captured."
        if !lines.isEmpty {
            do { summary = try await Claude.run("\(Claude.summary)\n\nCall:\n\(Notes.transcript(lines))") }
            catch { summary = "**Summary failed:** \(error.localizedDescription)" }
        }
        let md = Notes.markdown(start: startedAt, end: Date(), summary: summary, explanations: explanations, lines: lines)
        do { notesURL = try Notes.write(md, start: startedAt) } catch { fputs("notes write failed: \(error)\n", stderr) }
    }

    private func transcribe(_ speaker: Speaker, _ chunk: Chunk) {
        inflight.append(Task { @MainActor in
            guard let text = try? await whisper.transcribe(encodeWAV(chunk.samples)) else { return }
            let line = Line(start: chunk.start, speaker: speaker, text: text)
            // chunks from the two sources finish out of order, so insert by start time
            lines.insert(line, at: lines.firstIndex { $0.start > line.start } ?? lines.endIndex)
            onLine?(line)
        })
    }
}
