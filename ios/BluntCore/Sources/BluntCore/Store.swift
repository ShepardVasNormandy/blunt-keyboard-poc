import Foundation

/// Where the session keeps settings, shortcuts and each language's memory, as JSON blobs.
public protocol Store {
    func read(_ key: String) -> Data?
    func write(_ data: Data, _ key: String) throws
}

public struct FileStore: Store {
    private let directory: URL

    public init(directory: URL) { self.directory = directory }

    public func read(_ key: String) -> Data? { try? Data(contentsOf: file(key)) }

    public func write(_ data: Data, _ key: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: file(key), options: .atomic)
    }

    private func file(_ key: String) -> URL { directory.appendingPathComponent(key + ".json") }
}
