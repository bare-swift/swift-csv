// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

/// How records are separated.
public enum CSVTerminator: Sendable, Hashable {
    /// `\r`, `\n` or `\r\n` each end a record when reading. Writers emit `\r\n`.
    case crlf
    /// The given byte ends a record.
    case byte(UInt8)

    @inline(__always)
    func matches(_ b: UInt8) -> Bool {
        switch self {
        case .crlf: return b == 0x0D || b == 0x0A
        case .byte(let t): return b == t
        }
    }

    var isCRLF: Bool {
        if case .crlf = self { return true }
        return false
    }
}

/// When a writer puts quotes around a field.
public enum CSVQuoteStyle: Sendable, Hashable {
    /// Quote every field.
    case always
    /// Quote a field only when it contains a quote, delimiter, record
    /// terminator byte or comment byte. An empty record is written as `""`
    /// so that it survives a round trip.
    case necessary
    /// Quote every field that does not parse as a number (an integer or a
    /// floating-point value, including `inf` and `NaN`).
    case nonNumeric
    /// Never quote. The output may not parse back to the same data.
    case never
}

/// Which records a ``CSVReader`` trims of leading and trailing whitespace.
public enum CSVTrim: Sendable, Hashable {
    /// Trim nothing. This is the default.
    case none
    /// Trim the header row only.
    case headers
    /// Trim every record except the header row.
    case fields
    /// Trim the header row and every record.
    case all

    var trimsHeaders: Bool { self == .headers || self == .all }
    var trimsFields: Bool { self == .fields || self == .all }
}

/// A location in CSV input: a byte offset, a line number and a record index.
public struct CSVPosition: Sendable, Hashable, CustomStringConvertible {
    /// The byte offset from the start of the input, counting from 0.
    public var byte: Int
    /// The line number, counting `\n` bytes and starting at 1.
    public var line: Int
    /// The record index, counting from 0. The header row is record 0.
    public var record: Int

    /// Creates a position. The default is the start of the input.
    public init(byte: Int = 0, line: Int = 1, record: Int = 0) {
        self.byte = byte
        self.line = line
        self.record = record
    }

    public var description: String {
        "byte \(byte), line \(line), record \(record)"
    }
}
