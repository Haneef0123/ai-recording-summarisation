import Foundation

struct Chunk {
    let start: Date
    let samples: [Float]  // 16 kHz mono
}

/// Cuts a 16 kHz mono stream into speech chunks at a pause or at the max length.
struct Chunker {
    static let rate = 16000
    static let window = 1600  // 100 ms
    // Speech counts above 3x the quietest recent level, kept between 0.002 and 0.01 (about -54 to -40 dBFS).
    // The old fixed 0.01 dropped a phone's speaker heard through the room mic; the cap keeps it never less
    // sensitive than before to a noisy room.
    static let minRMS: Float = 0.002
    static let silenceRMS: Float = 0.01
    static let pauseWindows = 6  // 600 ms
    static let maxSamples = 6 * rate

    private let origin: Date
    private var consumed = 0  // samples dropped or emitted so far, to time each chunk
    private var pending: [Float] = []  // leftover that is less than one window
    private var buffer: [Float] = []
    private var voiced = 0
    private var quietRun = 0
    private var startSample = 0
    private var floor: Float = .infinity  // quietest recent level; creeps up so a noisier room is followed

    init(origin: Date = Date()) { self.origin = origin }

    mutating func add(_ samples: [Float]) -> [Chunk] {
        pending += samples
        var out: [Chunk] = []
        while pending.count >= Self.window {
            let w = Array(pending.prefix(Self.window))
            pending.removeFirst(Self.window)
            let level = Self.rms(w)
            floor = level < floor ? level : floor + (level - floor) * 0.002
            let quiet = level < min(Self.silenceRMS, max(Self.minRMS, floor * 3))
            consumed += Self.window  // every window counts, or a chunk after a 6 s cut starts too early
            if buffer.isEmpty {
                if quiet { continue }  // leading silence is never kept
                startSample = consumed - Self.window
            }
            buffer += w
            if quiet { quietRun += 1 } else { voiced += 1; quietRun = 0 }
            if quietRun >= Self.pauseWindows || buffer.count >= Self.maxSamples {
                if let chunk = cut() { out.append(chunk) }
            }
        }
        return out
    }

    mutating func flush() -> Chunk? { cut() }

    /// True while a stretch of speech is being collected, so the next chunk is still to come.
    var speaking: Bool { !buffer.isEmpty }

    private mutating func cut() -> Chunk? {
        defer { buffer = []; voiced = 0; quietRun = 0 }
        // a lone click is not speech; whisper would make something up from it
        guard voiced >= 2 else { return nil }
        let start = origin.addingTimeInterval(Double(startSample) / Double(Self.rate))
        return Chunk(start: start, samples: buffer)
    }

    private static func rms(_ w: [Float]) -> Float {
        (w.reduce(0) { $0 + $1 * $1 } / Float(w.count)).squareRoot()
    }
}

/// 16-bit PCM mono WAV at 16 kHz.
func encodeWAV(_ samples: [Float]) -> Data {
    var d = Data()
    func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
    let size = UInt32(samples.count * 2)
    d.append(contentsOf: Array("RIFF".utf8)); put(36 + size)
    d.append(contentsOf: Array("WAVEfmt ".utf8)); put(UInt32(16))
    put(UInt16(1)); put(UInt16(1))  // PCM, mono
    put(UInt32(Chunker.rate)); put(UInt32(Chunker.rate * 2))  // sample rate, byte rate
    put(UInt16(2)); put(UInt16(16))  // block align, bits
    d.append(contentsOf: Array("data".utf8)); put(size)
    for s in samples { put(Int16(max(-1, min(1, s)) * 32767)) }
    return d
}
