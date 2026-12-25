import Foundation

/// Cuts recorded bytes into equal chunks.
struct RemotePCMChunker: Sendable {
    let size: Int
    private var rest = Data()

    init(size: Int) { self.size = size }

    mutating func append(_ data: Data) -> [Data] {
        rest.append(data)
        var chunks: [Data] = []
        while rest.count >= size {
            chunks.append(Data(rest.prefix(size)))
            rest = Data(rest.dropFirst(size))
        }
        return chunks
    }

    /// The last, shorter piece.
    mutating func flush() -> Data? {
        defer { rest = Data() }
        return rest.isEmpty ? nil : rest
    }
}
