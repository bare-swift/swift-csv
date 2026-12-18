// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

/// Reads records from CSV data held in memory: the port of `csv::Reader`.
///
/// ```swift
/// var reader = CSVReader("city,pop\nBoston,4628910\nConcord,42695\n")
/// try reader.headers()          // ["city", "pop"]
/// while let record = try reader.readRecord() {
///     print(record[0], record[1])
/// }
/// ```
///
/// By default the first row is a header row: it is not returned by
/// ``readRecord()`` but by ``headers()``. Every record must have as many
/// fields as the first one unless ``Options/flexible`` is set.
///
/// Errors do not stop the reader. After an
/// ``CSVError/unequalLengths(position:expectedLength:length:)`` or
/// ``CSVError/invalidUTF8(position:field:validUpTo:)`` error, the next call
/// reads the next record.
///
/// For input that arrives in pieces, use ``CSVParser`` directly.
public struct CSVReader: Sendable {
    /// How a ``CSVReader`` parses and checks its input.
    public struct Options: Sendable, Hashable {
        /// The field delimiter. Default `,`.
        public var delimiter: UInt8
        /// The record terminator. Default ``CSVTerminator/crlf``.
        public var terminator: CSVTerminator
        /// The quote byte. Default `"`.
        public var quote: UInt8
        /// An escape byte for quotes in quoted fields. Default `nil`.
        public var escape: UInt8?
        /// Whether `""` in a quoted field means `"`. Default `true`.
        public var doubleQuote: Bool
        /// Whether quotes are special. Default `true`.
        public var quoting: Bool
        /// A byte that starts a comment line. Default `nil`.
        public var comment: UInt8?
        /// Whether the first row is a header row. Default `true`.
        public var hasHeaders: Bool
        /// Whether records may have different numbers of fields. Default
        /// `false`.
        public var flexible: Bool
        /// Which records to trim of whitespace. Default ``CSVTrim/none``.
        public var trim: CSVTrim

        public init(
            delimiter: UInt8 = UInt8(ascii: ","),
            terminator: CSVTerminator = .crlf,
            quote: UInt8 = UInt8(ascii: "\""),
            escape: UInt8? = nil,
            doubleQuote: Bool = true,
            quoting: Bool = true,
            comment: UInt8? = nil,
            hasHeaders: Bool = true,
            flexible: Bool = false,
            trim: CSVTrim = .none
        ) {
            self.delimiter = delimiter
            self.terminator = terminator
            self.quote = quote
            self.escape = escape
            self.doubleQuote = doubleQuote
            self.quoting = quoting
            self.comment = comment
            self.hasHeaders = hasHeaders
            self.flexible = flexible
            self.trim = trim
        }

        var parserOptions: CSVParser.Options {
            CSVParser.Options(
                delimiter: delimiter, terminator: terminator, quote: quote,
                escape: escape, doubleQuote: doubleQuote, quoting: quoting,
                comment: comment)
        }
    }

    private struct Headers: Sendable {
        var bytes: ByteRecord
        var strings: Result<StringRecord, CSVError>
    }

    /// The options this reader was created with.
    public let options: Options

    private let data: [UInt8]
    private var offset = 0
    private var parser: CSVParser
    private var storedHeaders: Headers?
    private var firstFieldCount: Int?
    private var current = CSVPosition()
    private var first = false
    private var seeked = false
    private var eof = false

    /// Creates a reader over CSV bytes.
    public init(_ data: [UInt8], options: Options = Options()) {
        self.data = data
        self.options = options
        self.parser = CSVParser(options: options.parserOptions)
    }

    /// Creates a reader over the UTF-8 of a string.
    public init(_ string: String, options: Options = Options()) {
        self.init(Array(string.utf8), options: options)
    }

    /// The position of the next record: its byte offset, line and index.
    public var position: CSVPosition { current }

    /// Whether all records have been read.
    public var isDone: Bool { eof }

    /// Whether the first row is treated as a header row.
    public var hasHeaders: Bool { options.hasHeaders }

    // MARK: Headers

    /// The first row of the data, as strings, reading it if needed.
    ///
    /// The first row is available here whether or not ``Options/hasHeaders``
    /// is set. For empty data it is an empty record.
    ///
    /// - Throws: ``CSVError/invalidUTF8(position:field:validUpTo:)`` if the
    ///   first row is not valid UTF-8.
    @discardableResult
    public mutating func headers() throws(CSVError) -> StringRecord {
        if storedHeaders == nil {
            let (record, _) = try readByteRecordImpl()
            setHeaders(bytes: record)
        }
        return try storedHeaders!.strings.get()
    }

    /// The first row of the data, as bytes, reading it if needed.
    @discardableResult
    public mutating func byteHeaders() throws(CSVError) -> ByteRecord {
        if storedHeaders == nil {
            let (record, _) = try readByteRecordImpl()
            setHeaders(bytes: record)
        }
        return storedHeaders!.bytes
    }

    /// Replaces the headers. Automatic header detection is turned off.
    public mutating func setHeaders(_ headers: StringRecord) {
        var bytes = ByteRecord(headers)
        var strings = headers
        if options.trim.trimsHeaders {
            strings.trim()
            bytes.trim()
        }
        storedHeaders = Headers(bytes: bytes, strings: .success(strings))
    }

    /// Replaces the headers with raw bytes. Automatic header detection is
    /// turned off.
    public mutating func setByteHeaders(_ headers: ByteRecord) {
        setHeaders(bytes: headers)
    }

    private mutating func setHeaders(bytes: ByteRecord) {
        var bytes = bytes
        var strings: Result<StringRecord, CSVError>
        // Validate before trimming, as the csv crate does.
        if let (field, valid) = bytes.firstInvalidUTF8() {
            strings = .failure(.invalidUTF8(position: bytes.position, field: field, validUpTo: valid))
        } else {
            strings = .success(StringRecord(lossy: bytes))
        }
        if options.trim.trimsHeaders {
            if case .success(var s) = strings {
                s.trim()
                strings = .success(s)
            }
            bytes.trim()
        }
        storedHeaders = Headers(bytes: bytes, strings: strings)
    }

    // MARK: Records

    /// Reads the next record as raw bytes, or returns `nil` at the end.
    ///
    /// - Throws: ``CSVError/unequalLengths(position:expectedLength:length:)``
    ///   if the record's length differs from the first record's and the
    ///   reader is not flexible.
    public mutating func readByteRecord() throws(CSVError) -> ByteRecord? {
        if !seeked && !options.hasHeaders && !first, let headers = storedHeaders {
            // Without a header row, the first row (already read for
            // `headers()`) is the first record.
            first = true
            var record = headers.bytes
            if options.trim.trimsFields { record.trim() }
            return record.isEmpty ? nil : record
        }
        var (record, ok) = try readByteRecordImpl()
        first = true
        if !seeked && storedHeaders == nil {
            setHeaders(bytes: record)
            if options.hasHeaders {
                (record, ok) = try readByteRecordImpl()
            }
        }
        if options.trim.trimsFields { record.trim() }
        return ok ? record : nil
    }

    /// Reads the next record as strings, or returns `nil` at the end.
    ///
    /// - Throws: ``CSVError/unequalLengths(position:expectedLength:length:)``
    ///   as ``readByteRecord()`` does, or
    ///   ``CSVError/invalidUTF8(position:field:validUpTo:)`` if a field is
    ///   not valid UTF-8.
    public mutating func readRecord() throws(CSVError) -> StringRecord? {
        let start = current
        guard let bytes = try readByteRecord() else { return nil }
        if let (field, valid) = bytes.firstInvalidUTF8() {
            throw .invalidUTF8(position: start, field: field, validUpTo: valid)
        }
        var record = StringRecord(lossy: bytes)
        // String trimming also removes non-ASCII whitespace.
        if options.trim.trimsFields { record.trim() }
        return record
    }

    /// The remaining records as strings. Errors are included in order, and
    /// reading continues after them.
    public func records() -> Records {
        Records(reader: self)
    }

    /// The remaining records as raw bytes. Errors are included in order, and
    /// reading continues after them.
    public func byteRecords() -> ByteRecords {
        ByteRecords(reader: self)
    }

    /// Moves the reader to `position`, which should be one that
    /// ``position`` returned for the same data.
    ///
    /// The headers are read first, so they stay available after seeking.
    public mutating func seek(to position: CSVPosition) throws(CSVError) {
        try byteHeaders()
        seeked = true
        if position.byte == current.byte { return }
        offset = min(max(position.byte, 0), data.count)
        parser.reset()
        parser.line = position.line
        current = position
        eof = false
    }

    private mutating func readByteRecordImpl() throws(CSVError) -> (ByteRecord, Bool) {
        var record = ByteRecord()
        record.position = current
        if eof { return (record, false) }
        while true {
            let (result, consumed) = parser.readRecord(
                data[offset...], into: &record.bytes, ends: &record.ends)
            offset += consumed
            current.byte += consumed
            current.line = parser.line
            switch result {
            case .inputEmpty:
                continue
            case .record:
                try addRecord(record)
                return (record, true)
            case .end:
                eof = true
                return (record, false)
            }
        }
    }

    private mutating func addRecord(_ record: ByteRecord) throws(CSVError) {
        current.record += 1
        guard !options.flexible else { return }
        if let expected = firstFieldCount {
            if record.count != expected {
                throw .unequalLengths(
                    position: record.position, expectedLength: expected, length: record.count)
            }
        } else {
            firstFieldCount = record.count
        }
    }
}

extension CSVReader {
    /// A sequence of the remaining string records of a ``CSVReader``.
    public struct Records: Sequence, IteratorProtocol, Sendable {
        var reader: CSVReader

        public mutating func next() -> Result<StringRecord, CSVError>? {
            do {
                guard let record = try reader.readRecord() else { return nil }
                return .success(record)
            } catch {
                return .failure(error)
            }
        }
    }

    /// A sequence of the remaining byte records of a ``CSVReader``.
    public struct ByteRecords: Sequence, IteratorProtocol, Sendable {
        var reader: CSVReader

        public mutating func next() -> Result<ByteRecord, CSVError>? {
            do {
                guard let record = try reader.readByteRecord() else { return nil }
                return .success(record)
            } catch {
                return .failure(error)
            }
        }
    }
}
