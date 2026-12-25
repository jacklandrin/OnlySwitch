import Foundation
import Testing
@testable import OnlyRemoteFeature

struct RemotePCMChunkerTests {
    @Test func equalChunksAcrossAppends() {
        var chunker = RemotePCMChunker(size: 4)
        #expect(chunker.append(Data([1, 2, 3])) == [])
        #expect(chunker.append(Data([4, 5, 6])) == [Data([1, 2, 3, 4])])
        #expect(chunker.append(Data([7, 8, 9, 10, 11, 12, 13])) == [Data([5, 6, 7, 8]), Data([9, 10, 11, 12])])
        #expect(chunker.flush() == Data([13]))
        #expect(chunker.flush() == nil)
    }

    @Test func nothingToFlush() {
        var chunker = RemotePCMChunker(size: 4)
        #expect(chunker.flush() == nil)
        #expect(chunker.append(Data([1, 2, 3, 4])) == [Data([1, 2, 3, 4])])
        #expect(chunker.flush() == nil)
    }

    @Test func chunksKeepEveryByteInOrder() {
        let bytes = Data((0..<1_000).map { UInt8($0 % 251) })
        var chunker = RemotePCMChunker(size: 64)
        var chunks: [Data] = []
        for start in stride(from: 0, to: bytes.count, by: 7) {
            chunks += chunker.append(bytes[start..<min(start + 7, bytes.count)])
        }
        #expect(chunks.count == 15 && chunks.allSatisfy { $0.count == 64 })
        #expect(chunks.reduce(Data(), +) + (chunker.flush() ?? Data()) == bytes)
    }
}
