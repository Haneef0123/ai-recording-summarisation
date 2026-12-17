import AVFoundation
import CoreAudio

/// "Them" = global system-output tap, "Me" = default input. Both delivered as 16 kHz mono chunks.
final class AudioCapture {
    private let onChunk: (Speaker, Chunk) -> Void
    private var them = Chunker()
    private var me = Chunker()
    private let speakingLock = NSLock()
    private var themTalking = false
    /// True while the interviewer is in the middle of speech; read from the main thread, written on the audio thread.
    var themSpeaking: Bool { speakingLock.lock(); defer { speakingLock.unlock() }; return themTalking }

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let engine = AVAudioEngine()

    private static let target = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: Double(Chunker.rate), channels: 1, interleaved: false)!

    init(onChunk: @escaping (Speaker, Chunk) -> Void) { self.onChunk = onChunk }

    /// Each source fails on its own (e.g. a denied permission); the error goes to stderr.
    func start() async {
        do { try startThem() } catch { fputs("system audio capture failed: \(error)\n", stderr) }
        do { try await startMe() } catch { fputs("mic capture failed: \(error)\n", stderr) }
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        if let procID { AudioDeviceStop(aggregateID, procID); AudioDeviceDestroyIOProcID(aggregateID, procID) }
        procID = nil
        if aggregateID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregateID) }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
        if let c = them.flush() { onChunk(.them, c) }
        if let c = me.flush() { onChunk(.me, c) }
    }

    private func startThem() throws {
        // shortcut: our own process is not excluded (the app plays no audio), exclude it if it ever does
        let desc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        desc.name = "HuddleHelper"
        desc.isPrivate = true
        desc.muteBehavior = .unmuted
        try check(AudioHardwareCreateProcessTap(desc, &tapID), "create tap")

        // shortcut: bound to the output device at start; restart capture if the output device changes
        let output = try deviceUID(kAudioHardwarePropertyDefaultSystemOutputDevice)
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "HuddleHelper",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: output,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: desc.uuid.uuidString]],
        ]
        try check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID), "create aggregate")

        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout.size(ofValue: asbd))
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        try check(AudioObjectGetPropertyData(tapID, &addr, 0, nil, &size, &asbd), "tap format")
        let format = AVAudioFormat(streamDescription: &asbd)!
        let converter = AVAudioConverter(from: format, to: Self.target)!

        try check(AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, DispatchQueue(label: "them")) {
            [weak self] _, input, _, _, _ in
            guard let buf = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: input) else { return }
            self?.deliver(.them, Self.convert(buf, converter))
        }, "io proc")
        try check(AudioDeviceStart(aggregateID, procID), "start device")
    }

    private func startMe() async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            throw NSError(domain: "HuddleHelper", code: 1, userInfo: [NSLocalizedDescriptionKey: "microphone access denied"])
        }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let converter = AVAudioConverter(from: format, to: Self.target)!
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buf, _ in
            self?.deliver(.me, Self.convert(buf, converter))
        }
        try engine.start()
    }

    private func deliver(_ speaker: Speaker, _ samples: [Float]) {
        let chunks = speaker == .them ? them.add(samples) : me.add(samples)
        if speaker == .them { speakingLock.lock(); themTalking = them.speaking; speakingLock.unlock() }
        for c in chunks { onChunk(speaker, c) }
    }

    private static func convert(_ buf: AVAudioPCMBuffer, _ converter: AVAudioConverter) -> [Float] {
        let capacity = AVAudioFrameCount(Double(buf.frameLength) * target.sampleRate / buf.format.sampleRate) + 16
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return [] }
        var given = false
        converter.convert(to: out, error: nil) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return buf
        }
        return Array(UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength)))
    }

    private func deviceUID(_ selector: AudioObjectPropertySelector) throws -> String {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        try check(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device), "output device")
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        addr.mSelector = kAudioDevicePropertyDeviceUID
        try check(AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &uid), "device uid")
        return uid!.takeRetainedValue() as String
    }

    private func check(_ status: OSStatus, _ what: String) throws {
        guard status == noErr else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [NSLocalizedDescriptionKey: "\(what) (OSStatus \(status))"])
        }
    }
}
