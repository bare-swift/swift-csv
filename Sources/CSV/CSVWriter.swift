// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

/// Writes CSV records to an in-memory buffer: the port of `csv::Writer`.
///
/// ```swift
/// var writer = CSVWriter()
/// try writer.writeRecord(["city", "note"])
/// try writer.writeRecord(["Boston", "has \"quotes\", commas"])
/// writer.string
/// // city,note
/// // Boston,"has ""quotes"", commas"
/// ```
///
/// Fields are quoted only when needed (``CSVQuoteStyle/necessary``), and a
/// record that is a single empty field is written as `""` so it reads back.
/// Every record must have as many fields as the first one unless
/// ``Options/flexible`` is set.
public struct CSVWriter: Sendable {
    /// How a ``CSVWriter`` formats and checks its output.
    public struct Options: Sendable, Hashable {
        /// The field delimiter. Default `,`.
        public var delimiter: UInt8
        /// The record terminator. Default `.byte(\n)`.
        public var terminator: CSVTerminator
        /// When fields are quoted. Default ``CSVQuoteStyle/necessary``.
        public var quoteStyle: CSVQuoteStyle
        /// The quote byte. Default `"`.
        public var quote: UInt8
        /// The escape byte used when ``doubleQuote`` is `false`. Default `\`.
        public var escape: UInt8
        /// Whether quotes in a quoted field are doubled. Default `true`.
        public var doubleQuote: Bool
        /// A comment byte to protect against. Default `nil`.
        public var comment: UInt8?
        /// Whether records may have different numbers of fields. Default
        /// `false`.
        public var flexible: Bool

        public init(
            delimiter: UInt8 = UInt8(ascii: ","),
            terminator: CSVTerminator = .byte(UInt8(ascii: "\n")),
            quoteStyle: CSVQuoteStyle = .necessary,
            quote: UInt8 = UInt8(ascii: "\""),
            escape: UInt8 = UInt8(ascii: "\\"),
            doubleQuote: Bool = true,
            comment: UInt8? = nil,
            flexible: Bool = false
        ) {
            self.delimiter = delimiter
            self.terminator = terminator
            self.quoteStyle = quoteStyle
            self.quote = quote
            self.escape = escape
            self.doubleQuote = doubleQuote
            self.comment = comment
            self.flexible = flexible
        }

        var formatterOptions: CSVFormatter.Options {
            CSVFormatter.Options(
                delimiter: delimiter, terminator: terminator, quoteStyle: quoteStyle,
                quote: quote, escape: escape, doubleQuote: doubleQuote, comment: comment)
        }
    }

    /// The options this writer was created with.
    public let options: Options

    /// The CSV written so far.
    public private(set) var bytes: [UInt8] = []

    private var formatter: CSVFormatter
    private var firstFieldCount: Int?
    private var fieldsWritten = 0

    /// Creates a writer.
    public init(options: Options = Options()) {
        self.options = options
        self.formatter = CSVFormatter(options: options.formatterOptions)
    }

    /// The CSV written so far, decoded as UTF-8.
    public var string: String {
        String(decoding: bytes, as: UTF8.self)
    }

    /// Writes a record of string fields and its terminator.
    ///
    /// - Throws: ``CSVError/unequalLengths(position:expectedLength:length:)``
    ///   if the writer is not flexible and the record's length differs from
    ///   the first record's. The fields have already been written when this
    ///   is thrown, but the terminator has not.
    public mutating func writeRecord<S: Sequence>(_ record: S) throws(CSVError)
    where S.Element: StringProtocol {
        for field in record { writeField(field) }
        try endRecord()
    }

    /// Writes a record of byte fields, such as a ``ByteRecord``, and its
    /// terminator.
    ///
    /// - Throws: ``CSVError/unequalLengths(position:expectedLength:length:)``
    ///   as the string overload does.
    public mutating func writeRecord<S: Sequence>(_ record: S) throws(CSVError)
    where S.Element: Collection, S.Element.Element == UInt8 {
        for field in record { writeField(bytes: field) }
        try endRecord()
    }

    /// Writes one field of the current record.
    public mutating func writeField<S: StringProtocol>(_ field: S) {
        writeField(bytes: field.utf8)
    }

    /// Writes one field of the current record as raw bytes.
    public mutating func writeField<C: Collection<UInt8>>(bytes field: C) {
        if fieldsWritten > 0 {
            formatter.delimiter(into: &bytes)
        }
        formatter.field(field, into: &bytes)
        fieldsWritten += 1
    }

    /// Ends the current record, written with ``writeField(_:)``, by writing
    /// a terminator.
    ///
    /// - Throws: ``CSVError/unequalLengths(position:expectedLength:length:)``
    ///   if the writer is not flexible and the record's length differs from
    ///   the first record's.
    public mutating func endRecord() throws(CSVError) {
        if !options.flexible {
            if let expected = firstFieldCount {
                if expected != fieldsWritten {
                    throw .unequalLengths(
                        position: nil, expectedLength: expected, length: fieldsWritten)
                }
            } else {
                firstFieldCount = fieldsWritten
            }
        }
        formatter.terminator(into: &bytes)
        fieldsWritten = 0
    }

    /// Completes a final record that has no terminator, closing an open
    /// quoted field. Not needed when every record was ended.
    public mutating func finish() {
        formatter.finish(into: &bytes)
    }
}
