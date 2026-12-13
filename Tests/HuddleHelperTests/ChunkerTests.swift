import XCTest
@testable import HuddleHelper

final class ChunkerTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private func tone(_ seconds: Double) -> [Float] {
        (0..<Int(seconds * 16000)).map { 0.2 * sin(Float($0) * 0.1) }
    }
    private func silence(_ seconds: Double) -> [Float] { Array(repeating: 0, count: Int(seconds * 16000)) }

    func testCutsOnPause() {
        var c = Chunker(origin: t0)
        let chunks = c.add(silence(0.5) + tone(1) + silence(0.7) + tone(0.3))
        XCTAssertEqual(chunks.count, 1)
        XCTAssertEqual(chunks[0].start.timeIntervalSince(t0), 0.5, accuracy: 0.001)
        XCTAssertEqual(Double(chunks[0].samples.count) / 16000, 1.6, accuracy: 0.11)
    }

    func testQuietSpeechInAQuietRoomIsKept() {
        // rms about 0.007: under the old fixed 0.01 threshold, well above a 0.0003 room hum
        let hum = (0..<8000).map { 0.0004 * sin(Float($0) * 0.05) }
        let quietSpeech = (0..<16000).map { 0.01 * sin(Float($0) * 0.1) }
        var c = Chunker(origin: t0)
        XCTAssertEqual(c.add(hum + quietSpeech + silence(0.7)).count, 1)
    }

    func testNoisyRoomKeepsTheOldThreshold() {
        // rms about 0.007 sustained is background noise, not speech
        let noise = (0..<48000).map { 0.01 * sin(Float($0) * 0.1) }
        var c = Chunker(origin: t0)
        XCTAssertTrue(c.add(noise).isEmpty)
    }

    func testChunkAfterASixSecondCutStartsWhereItBegan() {
        var c = Chunker(origin: t0)
        XCTAssertEqual(c.add(tone(8)).count, 1)
        let rest = c.flush()
        XCTAssertEqual(rest!.start.timeIntervalSince(t0), 6.0, accuracy: 0.001)
    }

    func testCutsAtSixSeconds() {
        var c = Chunker(origin: t0)
        let chunks = c.add(tone(7))
        XCTAssertEqual(chunks.count, 1)
        XCTAssertEqual(chunks[0].samples.count, 96000)
    }

    func testSilentAndClickChunksDropped() {
        var c = Chunker(origin: t0)
        XCTAssertTrue(c.add(silence(10)).isEmpty)
        XCTAssertTrue(c.add(tone(0.1) + silence(1)).isEmpty)
        XCTAssertNil(c.flush())
    }

    func testWAVHeader() {
        let d = encodeWAV(Array(repeating: 0.5, count: 100))
        func u32(_ o: Int) -> UInt32 { d.subdata(in: o..<o + 4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) } }
        func u16(_ o: Int) -> UInt16 { d.subdata(in: o..<o + 2).withUnsafeBytes { $0.loadUnaligned(as: UInt16.self) } }
        XCTAssertEqual(String(decoding: d[0..<4], as: UTF8.self), "RIFF")
        XCTAssertEqual(String(decoding: d[8..<16], as: UTF8.self), "WAVEfmt ")
        XCTAssertEqual(u16(20), 1)  // PCM
        XCTAssertEqual(u16(22), 1)  // mono
        XCTAssertEqual(u32(24), 16000)
        XCTAssertEqual(u16(34), 16)
        XCTAssertEqual(String(decoding: d[36..<40], as: UTF8.self), "data")
        XCTAssertEqual(u32(40), 200)
        XCTAssertEqual(u32(4), 236)
        XCTAssertEqual(d.count, 244)
    }
}
