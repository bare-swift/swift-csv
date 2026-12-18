// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

/// A low-level CSV writer that quotes fields and emits delimiters and record
/// terminators: the port of `csv_core::Writer`.
///
/// It appends to a byte buffer you own and keeps only the little state it
/// needs between calls, so a field may be written in several pieces.
///
/// ```swift
/// var formatter = CSVFormatter()
/// var out: [UInt8] = []
/// formatter.field(Array("a,b".utf8), into: &out)
/// formatter.delimiter(into: &out)
/// formatter.field(Array("c".utf8), into: &out)
/// formatter.terminator(into: &out)
/// // out == Array("\"a,b\",c\n".utf8)
/// ```
///
/// Most code should use ``CSVWriter``, which also checks record lengths.
public struct CSVFormatter: Sendable {
    /// The CSV dialect a ``CSVFormatter`` writes.
    public struct Options: Sendable, Hashable {
        /// The field delimiter. Default `,`.
        public var delimiter: UInt8
        /// The record terminator. Default `.byte(\n)`.
        public var terminator: CSVTerminator
        /// When fields are quoted. Default ``CSVQuoteStyle/necessary``.
        public var quoteStyle: CSVQuoteStyle
        /// The quote byte. Default `"`.
        public var quote: UInt8
        /// The byte written before a quote inside a quoted field when
        /// ``doubleQuote`` is `false`. Default `\`.
        public var escape: UInt8
        /// Whether a quote inside a quoted field is written as two quotes.
        /// Default `true`.
        public var doubleQuote: Bool
        /// A comment byte. Fields containing it are quoted, so that a record
        /// can't be read back as a comment. Default `nil`.
        public var comment: UInt8?

        public init(
            delimiter: UInt8 = UInt8(ascii: ","),
            terminator: CSVTerminator = .byte(UInt8(ascii: "\n")),
            quoteStyle: CSVQuoteStyle = .necessary,
            quote: UInt8 = UInt8(ascii: "\""),
            escape: UInt8 = UInt8(ascii: "\\"),
            doubleQuote: Bool = true,
            comment: UInt8? = nil
        ) {
            self.delimiter = delimiter
            self.terminator = terminator
            self.quoteStyle = quoteStyle
            self.quote = quote
            self.escape = escape
            self.doubleQuote = doubleQuote
            self.comment = comment
        }
    }

    /// The dialect this formatter writes.
    public let options: Options

    private let requiresQuotes: [Bool]
    private var inField = false
    private var quoting = false
    private var recordBytes = 0

    /// Creates a formatter for the given dialect.
    public init(options: Options = Options()) {
        self.options = options
        var rq = [Bool](repeating: false, count: 256)
        rq[Int(options.delimiter)] = true
        rq[Int(options.quote)] = true
        if !options.doubleQuote {
            // The escape byte only needs quoting when it escapes quotes.
            rq[Int(options.escape)] = true
        }
        switch options.terminator {
        case .crlf, .byte(0x0A), .byte(0x0D):
            // Readers treat both bytes as terminators by default, so quote
            // both even when only one is written.
            rq[0x0D] = true
            rq[0x0A] = true
        case .byte(let b):
            rq[Int(b)] = true
        }
        if let c = options.comment {
            // Quote a comment byte anywhere, so a first field that starts
            // with it is not read back as a comment.
            rq[Int(c)] = true
        }
        self.requiresQuotes = rq
    }

    /// Writes (part of) a field.
    ///
    /// The first call for a field decides whether to quote it, based on the
    /// bytes it is given. Later calls for the same field continue in the same
    /// mode until ``delimiter(into:)``, ``terminator(into:)`` or
    /// ``finish(into:)`` is called.
    public mutating func field<C: Collection<UInt8>>(_ input: C, into output: inout [UInt8]) {
        let before = output.count
        if !inField {
            quoting = shouldQuote(input)
            if quoting {
                output.append(options.quote)
            }
            inField = true
        }
        if quoting {
            CSVFormatter.quote(
                input, into: &output,
                quote: options.quote, escape: options.escape,
                doubleQuote: options.doubleQuote)
        } else {
            output.append(contentsOf: input)
        }
        recordBytes += output.count - before
    }

    /// Ends the current field and writes a delimiter.
    public mutating func delimiter(into output: inout [UInt8]) {
        if quoting {
            output.append(options.quote)
            recordBytes += 1
            quoting = false
        }
        output.append(options.delimiter)
        recordBytes += 1
        inField = false
    }

    /// Ends the current record and writes a record terminator.
    ///
    /// A record with no bytes at all is written as `""`, so that it reads
    /// back as one empty field rather than being skipped.
    public mutating func terminator(into output: inout [UInt8]) {
        if recordBytes == 0 {
            output.append(options.quote)
            output.append(options.quote)
            recordBytes += 2
        }
        if quoting {
            output.append(options.quote)
            recordBytes += 1
            quoting = false
        }
        switch options.terminator {
        case .crlf:
            output.append(0x0D)
            output.append(0x0A)
        case .byte(let b):
            output.append(b)
        }
        recordBytes = 0
        inField = false
    }

    /// Closes an open quoted field, or writes `""` for a lone empty field, so
    /// that output without a final terminator is complete.
    public mutating func finish(into output: inout [UInt8]) {
        if recordBytes == 0 && inField {
            output.append(options.quote)
            output.append(options.quote)
            recordBytes += 2
        }
        guard quoting else { return }
        output.append(options.quote)
        recordBytes = 0
        inField = false
        quoting = false
    }

    /// Whether `byte` forces a field to be quoted under
    /// ``CSVQuoteStyle/necessary``.
    public func isSpecialByte(_ byte: UInt8) -> Bool {
        requiresQuotes[Int(byte)]
    }

    /// Whether this formatter would quote a field with these bytes.
    public func shouldQuote<C: Collection<UInt8>>(_ input: C) -> Bool {
        switch options.quoteStyle {
        case .always: return true
        case .never: return false
        case .nonNumeric: return CSVFormatter.isNonNumeric(input)
        case .necessary: return input.contains { requiresQuotes[Int($0)] }
        }
    }

    /// Appends `input` with every `quote` byte escaped: doubled, or preceded
    /// by `escape` when `doubleQuote` is `false`. The surrounding quotes are
    /// not written.
    public static func quote<C: Collection<UInt8>>(
        _ input: C,
        into output: inout [UInt8],
        quote: UInt8 = UInt8(ascii: "\""),
        escape: UInt8 = UInt8(ascii: "\\"),
        doubleQuote: Bool = true
    ) {
        for b in input {
            if b == quote {
                output.append(doubleQuote ? quote : escape)
            }
            output.append(b)
        }
    }

    /// Whether `input` is *not* a number as Rust's `f64` or `i128` parsers
    /// would read it.
    ///
    /// Numbers are an optional sign followed by `inf`, `infinity` or `nan`
    /// (any case), or by digits with an optional fraction and exponent, such
    /// as `42`, `-1.5`, `.5`, `3.` and `6.02e23`.
    public static func isNonNumeric<C: Collection<UInt8>>(_ input: C) -> Bool {
        !isRustFloat(Array(input))
    }

    private static func isRustFloat(_ s: [UInt8]) -> Bool {
        var i = 0
        let n = s.count
        if i < n && (s[i] == UInt8(ascii: "+") || s[i] == UInt8(ascii: "-")) {
            i += 1
        }
        let rest = s[i...].map { $0 | 0x20 }  // ASCII lower-case
        if rest.elementsEqual("inf".utf8)
            || rest.elementsEqual("infinity".utf8)
            || rest.elementsEqual("nan".utf8) {
            return true
        }
        func isDigit(_ b: UInt8) -> Bool { b >= 0x30 && b <= 0x39 }
        var intDigits = 0
        while i < n && isDigit(s[i]) { i += 1; intDigits += 1 }
        var fracDigits = 0
        if i < n && s[i] == UInt8(ascii: ".") {
            i += 1
            while i < n && isDigit(s[i]) { i += 1; fracDigits += 1 }
        }
        if intDigits == 0 && fracDigits == 0 { return false }
        if i < n && (s[i] == UInt8(ascii: "e") || s[i] == UInt8(ascii: "E")) {
            i += 1
            if i < n && (s[i] == UInt8(ascii: "+") || s[i] == UInt8(ascii: "-")) {
                i += 1
            }
            var expDigits = 0
            while i < n && isDigit(s[i]) { i += 1; expDigits += 1 }
            if expDigits == 0 { return false }
        }
        return i == n
    }
}
