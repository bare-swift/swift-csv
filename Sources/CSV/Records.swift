// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

/// One CSV record as raw bytes: a collection of fields, each an
/// `ArraySlice<UInt8>`.
///
/// Fields are stored contiguously with their end offsets, as in the `csv`
/// crate, so reading a record costs two allocations however many fields it
/// has. Equality compares fields only, not ``position``.
public struct ByteRecord: Sendable, RandomAccessCollection, Equatable, CustomStringConvertible {
    var bytes: [UInt8]
    var ends: [Int]

    /// Where this record started in its input, if it was read by a
    /// ``CSVReader``.
    public var position: CSVPosition?

    /// Creates an empty record.
    public init() {
        bytes = []
        ends = []
    }

    /// Creates a record from string fields, stored as UTF-8.
    public init<S: Sequence>(_ fields: S) where S.Element: StringProtocol {
        self.init()
        for f in fields { append(f.utf8) }
    }

    /// Creates a record from byte fields.
    public init<S: Sequence>(fields: S) where S.Element: Sequence<UInt8> {
        self.init()
        for f in fields { append(f) }
    }

    /// Creates a byte record holding the UTF-8 of a string record.
    public init(_ record: StringRecord) {
        self.init(record.fields)
        position = record.position
    }

    public var startIndex: Int { 0 }
    public var endIndex: Int { ends.count }

    public subscript(i: Int) -> ArraySlice<UInt8> {
        let start = i == 0 ? 0 : ends[i - 1]
        return bytes[start..<ends[i]]
    }

    /// Adds a field to the end of the record.
    public mutating func append<S: Sequence<UInt8>>(_ field: S) {
        bytes.append(contentsOf: field)
        ends.append(bytes.count)
    }

    /// Removes every field. The position is kept.
    public mutating func removeAll() {
        bytes.removeAll(keepingCapacity: true)
        ends.removeAll(keepingCapacity: true)
    }

    /// Removes ASCII whitespace (space, `\t`, `\n`, `\x0C`, `\r`) from both
    /// ends of every field.
    public mutating func trim() {
        if isEmpty { return }
        var trimmed = ByteRecord()
        trimmed.bytes.reserveCapacity(bytes.count)
        trimmed.ends.reserveCapacity(ends.count)
        trimmed.position = position
        for field in self {
            var lo = field.startIndex
            var hi = field.endIndex
            while lo < hi && isASCIIWhitespace(field[lo]) { lo += 1 }
            while hi > lo && isASCIIWhitespace(field[hi - 1]) { hi -= 1 }
            trimmed.append(field[lo..<hi])
        }
        self = trimmed
    }

    /// The first field that is not valid UTF-8, if any, and how many of its
    /// bytes are valid.
    func firstInvalidUTF8() -> (field: Int, validUpTo: Int)? {
        if bytes.allSatisfy({ $0 < 0x80 }) { return nil }
        for (i, field) in self.enumerated() {
            if let valid = utf8ValidUpTo(field) {
                return (i, valid)
            }
        }
        return nil
    }

    public static func == (lhs: ByteRecord, rhs: ByteRecord) -> Bool {
        lhs.count == rhs.count && lhs.elementsEqual(rhs)
    }

    public var description: String {
        "ByteRecord(" + map { "\"" + String(decoding: $0, as: UTF8.self) + "\"" }
            .joined(separator: ", ") + ")"
    }
}

/// One CSV record whose fields are all valid UTF-8: a collection of
/// `String` fields.
///
/// Equality compares fields only, not ``position``.
public struct StringRecord: Sendable, RandomAccessCollection, Equatable, CustomStringConvertible {
    var fields: [String]

    /// Where this record started in its input, if it was read by a
    /// ``CSVReader``.
    public var position: CSVPosition?

    /// Creates an empty record.
    public init() {
        fields = []
    }

    /// Creates a record from string fields.
    public init<S: Sequence>(_ fields: S) where S.Element: StringProtocol {
        self.fields = fields.map { String($0) }
    }

    /// Converts a byte record, checking that every field is valid UTF-8.
    ///
    /// - Throws: ``CSVError/invalidUTF8(position:field:validUpTo:)`` with a
    ///   `nil` position, naming the first bad field.
    public init(validating record: ByteRecord) throws(CSVError) {
        if let (field, valid) = record.firstInvalidUTF8() {
            throw .invalidUTF8(position: nil, field: field, validUpTo: valid)
        }
        fields = record.map { String(decoding: $0, as: UTF8.self) }
        position = record.position
    }

    /// Converts a byte record, replacing invalid UTF-8 with U+FFFD.
    public init(lossy record: ByteRecord) {
        fields = record.map { String(decoding: $0, as: UTF8.self) }
        position = record.position
    }

    public var startIndex: Int { 0 }
    public var endIndex: Int { fields.count }

    public subscript(i: Int) -> String { fields[i] }

    /// Adds a field to the end of the record.
    public mutating func append<S: StringProtocol>(_ field: S) {
        fields.append(String(field))
    }

    /// Removes every field. The position is kept.
    public mutating func removeAll() {
        fields.removeAll(keepingCapacity: true)
    }

    /// Removes Unicode whitespace (the `White_Space` property, as Rust's
    /// `str::trim`) from both ends of every field.
    public mutating func trim() {
        fields = fields.map { field in
            let scalars = field.unicodeScalars
            guard let first = scalars.firstIndex(where: { !$0.properties.isWhitespace }) else {
                return ""
            }
            let last = scalars.lastIndex(where: { !$0.properties.isWhitespace })!
            return String(scalars[first...last])
        }
    }

    public var description: String {
        "StringRecord(" + fields.map { "\"" + $0 + "\"" }.joined(separator: ", ") + ")"
    }
}

@inline(__always)
func isASCIIWhitespace(_ b: UInt8) -> Bool {
    b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0C || b == 0x0D
}

/// Returns `nil` if `bytes` is valid UTF-8, or else the length of the longest
/// valid prefix, as Rust's `Utf8Error::valid_up_to`.
func utf8ValidUpTo(_ bytes: ArraySlice<UInt8>) -> Int? {
    var i = bytes.startIndex
    let end = bytes.endIndex
    while i < end {
        let b0 = bytes[i]
        if b0 < 0x80 {
            i += 1
            continue
        }
        let width: Int
        var lo: UInt8 = 0x80
        var hi: UInt8 = 0xBF
        switch b0 {
        case 0xC2...0xDF: width = 2
        case 0xE0: width = 3; lo = 0xA0
        case 0xE1...0xEC, 0xEE...0xEF: width = 3
        case 0xED: width = 3; hi = 0x9F
        case 0xF0: width = 4; lo = 0x90
        case 0xF1...0xF3: width = 4
        case 0xF4: width = 4; hi = 0x8F
        default: return i - bytes.startIndex
        }
        // The second byte has the tighter range; the rest are 80...BF.
        guard i + 1 < end, (lo...hi).contains(bytes[i + 1]) else {
            return i - bytes.startIndex
        }
        for k in 2..<width {
            guard i + k < end, (0x80...0xBF).contains(bytes[i + k]) else {
                return i - bytes.startIndex
            }
        }
        i += width
    }
    return nil
}
