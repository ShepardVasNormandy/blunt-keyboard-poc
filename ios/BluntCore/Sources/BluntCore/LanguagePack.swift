import Foundation

/// Read-only view over a file made by tools/pack.mjs, whose header describes the format.
/// The file is mapped, so its pages are clean memory the system can drop and reload.
public final class LanguagePack {
    public enum Failure: Error { case missing(Language), unreadable(URL), malformed(URL) }

    struct Record {
        var text, folded, cased, followers: UInt32
        var textLength, foldedLength, casedLength, followerCount: UInt8
        var zipf, unused: UInt16
    }
    struct Bucket { var key, start, count: UInt32 }
    package struct Follower {
        var packed: UInt32
        package var id: Int { Int(packed >> 8) }
        package var probability: Double { exp(-Double(packed & 255) / 10) }
    }

    public let language: Language
    public let count: Int

    private let memory: UnsafeRawPointer?
    private let length: Int
    private let records: UnsafeBufferPointer<Record>
    private let text: UnsafeBufferPointer<UInt16>
    private let followerPool: UnsafeBufferPointer<Follower>
    let starters: UnsafeBufferPointer<Follower>
    private let sorted: UnsafeBufferPointer<UInt32>
    private let firstIDs, endIDs: UnsafeBufferPointer<UInt32>
    private let firsts, ends: [UInt32: Range<Int>]
    private let probabilities: [Double]

    /// The pack shipped inside this package.
    public static func bundled(_ language: Language) throws -> LanguagePack {
        guard let url = Bundle.module.url(forResource: language.rawValue, withExtension: "pack") else { throw Failure.missing(language) }
        return try LanguagePack(contentsOf: url)
    }

    public init(contentsOf url: URL) throws {
        let file = open(url.path, O_RDONLY)
        guard file >= 0 else { throw Failure.unreadable(url) }
        defer { close(file) }
        let size = Int(lseek(file, 0, SEEK_END))
        guard size >= Self.headerSize, let map = mmap(nil, size, PROT_READ, MAP_PRIVATE, file, 0), map != MAP_FAILED else { throw Failure.unreadable(url) }
        let base = UnsafeRawPointer(map)
        guard let header = Header(base, size: size) else {
            munmap(map, size)
            throw Failure.malformed(url)
        }
        memory = base
        length = size
        language = header.language
        count = header.wordCount
        records = header.section(0)
        text = header.section(1)
        followerPool = header.section(2)
        starters = header.section(3)
        sorted = header.section(4)
        firsts = Self.directory(header.section(5))
        firstIDs = header.section(6)
        ends = Self.directory(header.section(7))
        endIDs = header.section(8)
        probabilities = (0...Int(records.lazy.map(\.zipf).max() ?? 0)).map { pow(10, Double($0) / 100 - 9) }
    }

    /// No words at all: the keyboard still types when a dictionary cannot be read.
    init(emptyFor language: Language) {
        self.language = language
        count = 0
        memory = nil
        length = 0
        records = .init(start: nil, count: 0)
        text = .init(start: nil, count: 0)
        followerPool = .init(start: nil, count: 0)
        starters = .init(start: nil, count: 0)
        sorted = .init(start: nil, count: 0)
        firstIDs = .init(start: nil, count: 0)
        endIDs = .init(start: nil, count: 0)
        firsts = [:]
        ends = [:]
        probabilities = []
    }

    deinit { if let memory { munmap(UnsafeMutableRawPointer(mutating: memory), length) } }

    // MARK: words, by id. The most frequent word is 0.

    package func word(_ id: Int) -> String {
        let r = records[id]
        return String(decoding: text[Int(r.text)..<Int(r.text) + Int(r.textLength)], as: UTF16.self)
    }

    func casedForm(_ id: Int) -> String? {
        let r = records[id]
        guard r.casedLength > 0 else { return nil }
        return String(decoding: text[Int(r.cased)..<Int(r.cased) + Int(r.casedLength)], as: UTF16.self)
    }

    @inline(__always) func spelling(_ id: Int) -> SpellingView {
        let r = records[id]
        let base = text.baseAddress! + Int(r.folded)
        return SpellingView(base: base, marks: r.folded == r.text ? base : base + Int(r.foldedLength), count: Int(r.foldedLength))
    }

    @inline(__always) package func probability(_ id: Int) -> Double { probabilities[Int(records[id].zipf)] }

    package func followers(_ id: Int) -> UnsafeBufferPointer<Follower> {
        let r = records[id]
        return .init(rebasing: followerPool[Int(r.followers)..<Int(r.followers) + Int(r.followerCount)])
    }

    package func id(of word: String) -> Int? {
        let wanted = Array(word.utf16)
        var low = 0, high = count
        while low < high {
            let mid = (low + high) / 2
            let r = records[Int(sorted[mid])]
            let here = text[Int(r.text)..<Int(r.text) + Int(r.textLength)]
            if here.elementsEqual(wanted) { return Int(sorted[mid]) }
            if here.lexicographicallyPrecedes(wanted) { low = mid + 1 } else { high = mid }
        }
        return nil
    }

    func ids(startingWith letter: UInt16) -> UnsafeBufferPointer<UInt32> {
        .init(rebasing: firstIDs[firsts[UInt32(letter)] ?? 0..<0])
    }

    func ids(from first: UInt16, to last: UInt16) -> UnsafeBufferPointer<UInt32> {
        .init(rebasing: endIDs[ends[UInt32(first) << 8 | UInt32(last)] ?? 0..<0])
    }

    // MARK: file header

    private static let sectionCount = 9
    private static let headerSize = 24 + sectionCount * 8

    private static func directory(_ buckets: UnsafeBufferPointer<Bucket>) -> [UInt32: Range<Int>] {
        Dictionary(uniqueKeysWithValues: buckets.map { ($0.key, Int($0.start)..<Int($0.start + $0.count)) })
    }

    private struct Header {
        let base: UnsafeRawPointer
        let language: Language
        let wordCount: Int

        init?(_ base: UnsafeRawPointer, size: Int) {
            let code = String(decoding: UnsafeRawBufferPointer(start: base + 8, count: 8).prefix { $0 != 0 }, as: UTF8.self)
            guard UnsafeRawBufferPointer(start: base, count: 8).elementsEqual("BLUNTPK1".utf8),
                  let language = Language(rawValue: code),
                  base.load(fromByteOffset: 20, as: UInt32.self) == UInt32(size) else { return nil }
            self.base = base
            self.language = language
            wordCount = Int(base.load(fromByteOffset: 16, as: UInt32.self))
            let strides = [MemoryLayout<Record>.stride, 2, 4, 4, 4, MemoryLayout<Bucket>.stride, 4, MemoryLayout<Bucket>.stride, 4]
            for (i, stride) in strides.enumerated() {
                let (offset, count) = entry(i)
                guard offset % 4 == 0, offset + count * stride <= size else { return nil }
            }
            guard entry(0).count == wordCount, entry(4).count == wordCount else { return nil }
        }

        func entry(_ i: Int) -> (offset: Int, count: Int) {
            (Int(base.load(fromByteOffset: 24 + 8 * i, as: UInt32.self)), Int(base.load(fromByteOffset: 28 + 8 * i, as: UInt32.self)))
        }

        func section<T>(_ i: Int) -> UnsafeBufferPointer<T> {
            let (offset, count) = entry(i)
            return .init(start: (base + offset).bindMemory(to: T.self, capacity: count), count: count)
        }
    }
}
