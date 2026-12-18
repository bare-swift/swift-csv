// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

/// The single error type thrown by this package.
///
/// The parser itself never fails: like the Rust `csv` crate, it prefers *a*
/// parse over *no* parse. Errors come from the checks layered on top of it.
///
/// This enum is not frozen. New cases may be added in a minor release, so
/// include a `default:` case when you switch over it.
public enum CSVError: Error, Sendable, Hashable, CustomStringConvertible {
    /// A field is not valid UTF-8.
    ///
    /// - `position`: where the record starts, when known.
    /// - `field`: the index of the first invalid field.
    /// - `validUpTo`: how many bytes at the start of that field are valid.
    case invalidUTF8(position: CSVPosition?, field: Int, validUpTo: Int)

    /// A record has a different number of fields than the first record, and
    /// the reader or writer is not flexible.
    ///
    /// `position` is where the record starts when reading, and `nil` when
    /// writing.
    case unequalLengths(position: CSVPosition?, expectedLength: Int, length: Int)

    /// The message the `csv` crate gives for the same error.
    public var description: String {
        switch self {
        case let .invalidUTF8(nil, field, validUpTo):
            return "CSV parse error: field \(field): "
                + "invalid utf-8: invalid UTF-8 in field \(field) near byte index \(validUpTo)"
        case let .invalidUTF8(pos?, field, validUpTo):
            return "CSV parse error: record \(pos.record) (line \(pos.line), field: \(field), "
                + "byte: \(pos.byte)): "
                + "invalid utf-8: invalid UTF-8 in field \(field) near byte index \(validUpTo)"
        case let .unequalLengths(nil, expected, length):
            return "CSV error: found record with \(length) fields, "
                + "but the previous record has \(expected) fields"
        case let .unequalLengths(pos?, expected, length):
            return "CSV error: record \(pos.record) (line: \(pos.line), byte: \(pos.byte)): "
                + "found record with \(length) fields, but the previous record has \(expected) fields"
        }
    }
}
