import CPlaybackTap
import Foundation
import MediaToolbox
import Testing

/// Calls the C SPSC ring directly. The concurrent test is meant to also run under `-enableThreadSanitizer YES`.
struct PlaybackTapRingTests {
    static let capacity = 1024

    /// Creates a ring, runs `body`, then drops the creation reference.
    func withRing(capacity: Int = capacity, _ body: (OpaquePointer) throws -> Void) throws {
        let ring = try #require(OSPTRingCreate(capacity), "OSPTRingCreate(\(capacity)) returned NULL")
        defer { OSPTRingRelease(ring) }
        try body(ring)
    }

    func write(_ ring: OpaquePointer, _ samples: [Float]) {
        samples.withUnsafeBufferPointer { OSPTRingWrite(ring, $0.baseAddress, $0.count) }
    }

    func read(_ ring: OpaquePointer, max: Int) -> [Float] {
        var destination = [Float](repeating: .nan, count: max)
        let copied = destination.withUnsafeMutableBufferPointer { OSPTRingRead(ring, $0.baseAddress, max) }
        return Array(destination.prefix(copied))
    }

    @Test func processTapDownmixesOnlyEnabledStereo() throws {
        try withRing { ring in
            OSPTRingSetSampleRate(ring, 48_000)
            #expect(OSPTRingSampleRate(ring) == 48_000)
            var samples: [Float] = [1, -1, 0.25, 0.75]
            samples.withUnsafeMutableBytes { bytes in
                let stereo = AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(bytes.count),
                                         mData: bytes.baseAddress)
                var input = AudioBufferList(mNumberBuffers: 1, mBuffers: stereo)
                OSPTRingWriteStereo(ring, &input)
                #expect(OSPTRingAvailable(ring) == 0)
                OSPTRingSetEnabled(ring, true)
                OSPTRingWriteStereo(ring, &input)
                input.mBuffers.mNumberChannels = 1
                OSPTRingWriteStereo(ring, &input)
            }
            #expect(read(ring, max: 8) == [0, 0.5])
        }
    }

    @Test func readsWhatWasWritten() throws {
        try withRing { ring in
            let samples = SignalFixtures.sine(440, rate: 48_000, n: 100)
            write(ring, samples)
            #expect(OSPTRingAvailable(ring) == 100)
            #expect(read(ring, max: 100) == samples)
            #expect(OSPTRingAvailable(ring) == 0)
        }
    }

    @Test func emptyRingReadsNothing() throws {
        try withRing { ring in
            #expect(OSPTRingAvailable(ring) == 0)
            #expect(read(ring, max: 64).isEmpty)
        }
    }

    @Test func zeroFrameWriteIsANoOp() throws {
        try withRing { ring in
            write(ring, [])
            #expect(OSPTRingAvailable(ring) == 0)
        }
    }

    @Test func partialReadsPreserveOrder() throws {
        try withRing { ring in
            let samples = SignalFixtures.ramp(count: 300)
            write(ring, samples)
            let first = read(ring, max: 128)
            #expect(OSPTRingAvailable(ring) == 172)
            let second = read(ring, max: 172)
            #expect(first + second == samples)
        }
    }

    @Test func readNeverReturnsMoreThanRequested() throws {
        try withRing { ring in
            write(ring, SignalFixtures.ramp(count: 500))
            #expect(read(ring, max: 10) == SignalFixtures.ramp(count: 10))
            #expect(OSPTRingAvailable(ring) == 490)
        }
    }

    @Test func wrapsAroundRepeatedlyWithoutLosingOrder() throws {
        // 700-frame chunks through a 1024-frame ring cross the wrap point on most iterations.
        try withRing { ring in
            var next = 0
            for _ in 0..<20 {
                let chunk = SignalFixtures.ramp(from: next, count: 700)
                write(ring, chunk)
                #expect(read(ring, max: 1024) == chunk, "chunk starting at \(next)")
                next += 700
            }
        }
    }

    @Test func overflowDropsOldestNotNewest() throws {
        try withRing { ring in
            write(ring, SignalFixtures.ramp(count: 1500))
            let values = read(ring, max: 2048)
            #expect(values.isEmpty == false)
            #expect(values.count <= Self.capacity)
            #expect(values.last == 1499)
            #expect((values.first ?? -1) >= 476)
            #expect(zip(values, values.dropFirst()).allSatisfy { $1 == $0 + 1 }, "values must stay contiguous")
        }
    }

    @Test func singleWriteLargerThanCapacityKeepsNewestFrames() throws {
        try withRing { ring in
            write(ring, SignalFixtures.ramp(count: 5000))
            let values = read(ring, max: 8192)
            #expect(values.count <= Self.capacity)
            #expect(values.last == 4999)
            #expect(zip(values, values.dropFirst()).allSatisfy { $1 == $0 + 1 })
        }
    }

    @Test func consumerSkipsAheadAfterBeingLapped() throws {
        try withRing { ring in
            write(ring, SignalFixtures.ramp(count: 100))
            _ = read(ring, max: 50)
            write(ring, SignalFixtures.ramp(from: 100, count: 3000))
            let values = read(ring, max: 4096)
            #expect(values.count <= Self.capacity)
            #expect(values.last == 3099)
            #expect((values.first ?? -1) > 50, "stale frames from before the lap must not be returned")
            #expect(OSPTRingAvailable(ring) == 0)
        }
    }

    @Test func availableNeverExceedsCapacity() throws {
        try withRing { ring in
            write(ring, SignalFixtures.ramp(count: 1000))
            write(ring, SignalFixtures.ramp(from: 1000, count: 1000))
            #expect(OSPTRingAvailable(ring) <= Self.capacity)
            #expect(OSPTRingAvailable(ring) > 0)
        }
    }

    @Test(arguments: [0, 1000, 3000])
    func rejectsCapacityThatIsNotAPositivePowerOfTwo(capacity: Int) {
        let ring = OSPTRingCreate(capacity)
        #expect(ring == nil)
        if let ring { OSPTRingRelease(ring) }
    }

    @Test(arguments: [256, 16_384])
    func acceptsPowerOfTwoCapacity(capacity: Int) throws {
        try withRing(capacity: capacity) { ring in
            write(ring, SignalFixtures.ramp(count: capacity))
            #expect(read(ring, max: capacity) == SignalFixtures.ramp(count: capacity))
        }
    }

    @Test func disabledFlagRoundTrips() throws {
        try withRing { ring in
            OSPTRingSetEnabled(ring, true)
            #expect(OSPTRingIsEnabled(ring))
            OSPTRingSetEnabled(ring, false)
            #expect(OSPTRingIsEnabled(ring) == false)
            OSPTRingSetEnabled(ring, true)
            #expect(OSPTRingIsEnabled(ring))
        }
    }

    @Test func unpreparedRingReportsNoFormat() throws {
        try withRing { ring in
            #expect(OSPTRingSampleRate(ring) == 0)
            #expect(OSPTRingFormatGeneration(ring) == 0)
        }
    }

    @Test func retainReleaseBalancesWithoutCrash() throws {
        let ring = try #require(OSPTRingCreate(Self.capacity))
        #expect(OSPTRingRetainCount(ring) == 1)
        OSPTRingRetain(ring)
        #expect(OSPTRingRetainCount(ring) == 2)
        OSPTRingRelease(ring)
        #expect(OSPTRingRetainCount(ring) == 1)
        OSPTRingRelease(ring)
    }

    @Test func mixedOutputTapRetainsRingUntilTapIsReleased() throws {
        guard #available(macOS 27, *) else { return }
        let ring = try #require(OSPTRingCreate(Self.capacity))
        defer { OSPTRingRelease(ring) }
        var tap: Unmanaged<MTAudioProcessingTap>?
        #expect(OSPTCreateMixedTap(ring, &tap) == noErr)
        let created = try #require(tap)
        #expect(OSPTRingRetainCount(ring) == 2)
        created.release()
        #expect(OSPTRingRetainCount(ring) == 1)
    }

    @Test func createTapRetainsRingUntilTapIsReleased() throws {
        let ring = try #require(OSPTRingCreate(16_384))
        defer { OSPTRingRelease(ring) }
        var tap: Unmanaged<MTAudioProcessingTap>?
        let status = OSPTCreateTap(ring, &tap)
        #expect(status == noErr)
        let created = try #require(tap, "OSPTCreateTap returned no tap")
        #expect(OSPTRingRetainCount(ring) == 2, "the tap's init callback retains the ring")
        created.release()
        #expect(OSPTRingRetainCount(ring) == 1, "the tap's finalize callback releases the ring")
    }

    @Test func concurrentProducerConsumerHasNoRaces() throws {
        let ring = try #require(OSPTRingCreate(16_384))
        defer { OSPTRingRelease(ring) }
        let sampleRate = 48_000.0
        let signal = SignalFixtures.sine(997, rate: sampleRate, n: Int(sampleRate), amp: 0.8)
        let producer = RingProducer(ring: ring, signal: signal, chunk: 512)
        let finished = DispatchGroup()
        finished.enter()
        let thread = Thread {
            producer.run()
            finished.leave()
        }
        thread.start()

        var destination = [Float](repeating: 0, count: 2048)
        var totalRead = 0
        var allInRange = true
        func drain() {
            let copied = destination.withUnsafeMutableBufferPointer { OSPTRingRead(ring, $0.baseAddress, 2048) }
            totalRead += copied
            allInRange = allInRange && destination.prefix(copied).allSatisfy { $0.isFinite && abs($0) <= 1 }
        }
        while finished.wait(timeout: .now()) == .timedOut { drain() }
        while OSPTRingAvailable(ring) > 0 { drain() }

        #expect(allInRange, "consumer observed a torn or garbage sample")
        #expect(totalRead > 0)
        #expect(totalRead <= signal.count)
        #expect(OSPTRingAvailable(ring) == 0)
    }
}

/// Producer side for the concurrency test. The ring is an SPSC structure: this type is only used by the producer thread.
private struct RingProducer: @unchecked Sendable {
    let ring: OpaquePointer
    let signal: [Float]
    let chunk: Int

    func run() {
        signal.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            var offset = 0
            while offset < buffer.count {
                let count = min(chunk, buffer.count - offset)
                OSPTRingWrite(ring, base + offset, count)
                offset += count
            }
        }
    }
}
