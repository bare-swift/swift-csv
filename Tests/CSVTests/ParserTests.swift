// SPDX-License-Identifier: Apache-2.0
// Port of csv-core 0.1.12 src/reader.rs tests.

import Testing
@testable import CSV

typealias Rows = [[String]]

/// One `parses_to!` case: input, expected rows and parser options.
struct ParseCase: Sendable, CustomTestStringConvertible {
    let name: String
    let data: String
    let expected: Rows
    let options: CSVParser.Options

    init(_ name: String, _ data: String, _ expected: Rows, _ options: CSVParser.Options = .init()) {
        self.name = name
        self.data = data
        self.expected = expected
        self.options = options
    }

    var testDescription: String { name }
}

func parseByField(_ parser: inout CSVParser, _ data: String) -> Rows {
    var input = Array(data.utf8)[...]
    var field: [UInt8] = []
    var rows: Rows = []
    var row: [String] = []
    while true {
        let (result, consumed) = parser.readField(input, into: &field)
        input = input.dropFirst(consumed)
        switch result {
        case .inputEmpty:
            if !input.isEmpty {
                Issue.record("missing input data")
                return rows
            }
        case .field(let recordEnd):
            row.append(String(decoding: field, as: UTF8.self))
            field.removeAll()
            if recordEnd {
                rows.append(row)
                row = []
            }
        case .end:
            return rows
        }
    }
}

func parseByRecord(_ parser: inout CSVParser, _ data: String) -> Rows {
    var input = Array(data.utf8)[...]
    var record: [UInt8] = []
    var ends: [Int] = []
    var rows: Rows = []
    while true {
        let (result, consumed) = parser.readRecord(input, into: &record, ends: &ends)
        input = input.dropFirst(consumed)
        switch result {
        case .inputEmpty:
            if !input.isEmpty {
                Issue.record("missing input data")
                return rows
            }
        case .record:
            var start = 0
            var row: [String] = []
            for end in ends {
                row.append(String(decoding: record[start..<end], as: UTF8.self))
                start = end
            }
            rows.append(row)
            record.removeAll()
            ends.removeAll()
        case .end:
            return rows
        }
    }
}

private func opts(_ change: (inout CSVParser.Options) -> Void) -> CSVParser.Options {
    var o = CSVParser.Options()
    change(&o)
    return o
}


let parseCases: [ParseCase] = [
    .init("one_row_one_field", "a", [["a"]]),
    .init("one_row_many_fields", "a,b,c", [["a", "b", "c"]]),
    .init("one_row_trailing_comma", "a,b,", [["a", "b", ""]]),
    .init("one_row_one_field_lf", "a\n", [["a"]]),
    .init("one_row_many_fields_lf", "a,b,c\n", [["a", "b", "c"]]),
    .init("one_row_trailing_comma_lf", "a,b,\n", [["a", "b", ""]]),
    .init("one_row_one_field_crlf", "a\r\n", [["a"]]),
    .init("one_row_many_fields_crlf", "a,b,c\r\n", [["a", "b", "c"]]),
    .init("one_row_trailing_comma_crlf", "a,b,\r\n", [["a", "b", ""]]),
    .init("one_row_one_field_cr", "a\r", [["a"]]),
    .init("one_row_many_fields_cr", "a,b,c\r", [["a", "b", "c"]]),
    .init("one_row_trailing_comma_cr", "a,b,\r", [["a", "b", ""]]),

    .init("many_rows_one_field", "a\nb", [["a"], ["b"]]),
    .init("many_rows_many_fields", "a,b,c\nx,y,z", [["a", "b", "c"], ["x", "y", "z"]]),
    .init("many_rows_trailing_comma", "a,b,\nx,y,", [["a", "b", ""], ["x", "y", ""]]),
    .init("many_rows_one_field_lf", "a\nb\n", [["a"], ["b"]]),
    .init("many_rows_many_fields_lf", "a,b,c\nx,y,z\n", [["a", "b", "c"], ["x", "y", "z"]]),
    .init("many_rows_trailing_comma_lf", "a,b,\nx,y,\n", [["a", "b", ""], ["x", "y", ""]]),
    .init("many_rows_one_field_crlf", "a\r\nb\r\n", [["a"], ["b"]]),
    .init("many_rows_many_fields_crlf", "a,b,c\r\nx,y,z\r\n", [["a", "b", "c"], ["x", "y", "z"]]),
    .init("many_rows_trailing_comma_crlf", "a,b,\r\nx,y,\r\n", [["a", "b", ""], ["x", "y", ""]]),
    .init("many_rows_one_field_cr", "a\rb\r", [["a"], ["b"]]),
    .init("many_rows_many_fields_cr", "a,b,c\rx,y,z\r", [["a", "b", "c"], ["x", "y", "z"]]),
    .init("many_rows_trailing_comma_cr", "a,b,\rx,y,\r", [["a", "b", ""], ["x", "y", ""]]),

    .init("trailing_lines_no_record", "\n\n\na,b,c\nx,y,z\n\n\n", [["a", "b", "c"], ["x", "y", "z"]]),
    .init("trailing_lines_no_record_cr", "\r\r\ra,b,c\rx,y,z\r\r\r", [["a", "b", "c"], ["x", "y", "z"]]),
    .init("trailing_lines_no_record_crlf", "\r\n\r\n\r\na,b,c\r\nx,y,z\r\n\r\n\r\n", [["a", "b", "c"], ["x", "y", "z"]]),

    .init("empty", "", []),
    .init("empty_lines", "\n\n\n\n", []),
    .init("empty_lines_interspersed", "\n\na,b\n\n\nx,y\n\n\nm,n\n", [["a", "b"], ["x", "y"], ["m", "n"]]),
    .init("empty_lines_crlf", "\r\n\r\n\r\n\r\n", []),
    .init("empty_lines_interspersed_crlf", "\r\n\r\na,b\r\n\r\n\r\nx,y\r\n\r\n\r\nm,n\r\n", [["a", "b"], ["x", "y"], ["m", "n"]]),
    .init("empty_lines_mixed", "\r\n\n\r\n\n", []),
    .init("empty_lines_interspersed_mixed", "\n\r\na,b\r\n\n\r\nx,y\r\n\n\r\nm,n\r\n", [["a", "b"], ["x", "y"], ["m", "n"]]),
    .init("empty_lines_cr", "\r\r\r\r", []),
    .init("empty_lines_interspersed_cr", "\r\ra,b\r\r\rx,y\r\r\rm,n\r", [["a", "b"], ["x", "y"], ["m", "n"]]),

    .init("term_weird", "zza,bzc,dzz", [["a", "b"], ["c", "d"]], opts { $0.terminator = .byte(UInt8(ascii: "z")) }),
    .init("ascii_delimited", "a\u{1f}b\u{1e}c\u{1f}d", [["a", "b"], ["c", "d"]], .ascii),

    .init("bom_at_start", "\u{feff}a", [["a"]]),
    .init("bom_in_field", "a\u{feff}", [["a\u{feff}"]]),
    .init("bom_at_field_start", "a,\u{feff}b", [["a", "\u{feff}b"]]),

    .init("quote_empty", "\"\"", [[""]]),
    .init("quote_lf", "\"\"\n", [[""]]),
    .init("quote_space", "\" \"", [[" "]]),
    .init("quote_inner_space", "\" a \"", [[" a "]]),
    .init("quote_outer_space", "  \"a\"  ", [["  \"a\"  "]]),
    .init("quote_change", "zaz", [["a"]], opts { $0.quote = UInt8(ascii: "z") }),
    .init("quote_delimiter", ",a,,b", [["a,b"]], opts { $0.quote = UInt8(ascii: ",") }),
    .init("quote_no_escapes", #""a\"b""#, [[#"a\b""#]]),
    .init("quote_escapes_no_double", #""a""b""#, [[#"a"b""#]], opts { $0.doubleQuote = false }),
    .init("quote_escapes", #""a\"b""#, [[#"a"b"#]], opts { $0.escape = UInt8(ascii: "\\") }),
    .init("quote_escapes_change", #""az"b""#, [[#"a"b"#]], opts { $0.escape = UInt8(ascii: "z") }),
    .init("quote_escapes_with_comma", #""\"A,B\"""#, [[#""A,B""#]], opts {
        $0.escape = UInt8(ascii: "\\")
        $0.doubleQuote = false
    }),
    .init("quoting_disabled", #""abc,foo""#, [[#""abc"#, #"foo""#]], opts { $0.quoting = false }),

    .init("delimiter_tabs", "a\tb", [["a", "b"]], opts { $0.delimiter = UInt8(ascii: "\t") }),
    .init("delimiter_weird", "azb", [["a", "b"]], opts { $0.delimiter = UInt8(ascii: "z") }),

    .init("extra_record_crlf_1", "foo\n1\n", [["foo"], ["1"]]),
    .init("extra_record_crlf_2", "foo\r\n1\r\n", [["foo"], ["1"]]),

    .init("comment_1", "foo\n# hi\nbar\n", [["foo"], ["bar"]], opts { $0.comment = UInt8(ascii: "#") }),
    .init("comment_2", "foo\n # hi\nbar\n", [["foo"], [" # hi"], ["bar"]], opts { $0.comment = UInt8(ascii: "#") }),
    .init("comment_3", "foo\n# hi\nbar\n", [["foo"], ["# hi"], ["bar"]], opts { $0.comment = UInt8(ascii: "\n") }),
    .init("comment_4", "foo,b#ar,baz", [["foo", "b#ar", "baz"]], opts { $0.comment = UInt8(ascii: "#") }),
    .init("comment_5", "foo,#bar,baz", [["foo", "#bar", "baz"]], opts { $0.comment = UInt8(ascii: "#") }),
]

@Suite("CSVParser (csv-core src/reader.rs)")
struct ParserTests {
    @Test(arguments: parseCases)
    func parsesTo(_ c: ParseCase) {
        for useNFA in [true, false] {
            let mode = useNFA ? "nfa" : "dfa"
            var parser = CSVParser(options: c.options)
            parser.useNFA = useNFA
            #expect(parseByField(&parser, c.data) == c.expected, "\(mode) by field")

            parser = CSVParser(options: c.options)
            parser.useNFA = useNFA
            #expect(parseByRecord(&parser, c.data) == c.expected, "\(mode) by record")
        }
    }

    /// `assert_read!`: one `readField` call, checking bytes consumed, bytes
    /// written and the result.
    func assertRead(
        _ parser: inout CSVParser, _ input: String, _ output: inout [UInt8],
        consumed: Int, written: Int, _ expected: CSVParser.ReadFieldResult,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let before = output.count
        let (result, nin) = parser.readField(Array(input.utf8), into: &output)
        #expect(nin == consumed, "input", sourceLocation: sourceLocation)
        #expect(output.count - before == written, "output", sourceLocation: sourceLocation)
        #expect(result == expected, "result", sourceLocation: sourceLocation)
    }

    @Test func streamEmpty() {
        var p = CSVParser()
        var out: [UInt8] = []
        assertRead(&p, "", &out, consumed: 0, written: 0, .end)
    }

    @Test func streamSpace() {
        var p = CSVParser()
        var out: [UInt8] = []
        assertRead(&p, " ", &out, consumed: 1, written: 1, .inputEmpty)
        assertRead(&p, "", &out, consumed: 0, written: 0, .field(recordEnd: true))
        assertRead(&p, "", &out, consumed: 0, written: 0, .end)
    }

    @Test func streamComma() {
        var p = CSVParser()
        var out: [UInt8] = []
        assertRead(&p, ",", &out, consumed: 1, written: 0, .field(recordEnd: false))
        assertRead(&p, "", &out, consumed: 0, written: 0, .field(recordEnd: true))
        assertRead(&p, "", &out, consumed: 0, written: 0, .end)
    }

    @Test func streamInputChunks() {
        var p = CSVParser()
        var out: [UInt8] = []
        assertRead(&p, "fo", &out, consumed: 2, written: 2, .inputEmpty)
        #expect(out == Array("fo".utf8))
        assertRead(&p, "oq", &out, consumed: 2, written: 2, .inputEmpty)
        #expect(out == Array("fooq".utf8))
        assertRead(&p, "uu", &out, consumed: 2, written: 2, .inputEmpty)
        #expect(out == Array("fooquu".utf8))
        assertRead(&p, "x", &out, consumed: 1, written: 1, .inputEmpty)
        #expect(out == Array("fooquux".utf8))
        assertRead(&p, "", &out, consumed: 0, written: 0, .field(recordEnd: true))
        assertRead(&p, "", &out, consumed: 0, written: 0, .end)
    }

    @Test func streamDoubledQuotes() {
        var p = CSVParser()
        var out: [UInt8] = []
        assertRead(&p, "\"fo\"", &out, consumed: 4, written: 2, .inputEmpty)
        #expect(out == Array("fo".utf8))
        assertRead(&p, "\"o", &out, consumed: 2, written: 2, .inputEmpty)
        #expect(out == Array("fo\"o".utf8))
        assertRead(&p, "", &out, consumed: 0, written: 0, .field(recordEnd: true))
        assertRead(&p, "", &out, consumed: 0, written: 0, .end)
    }

    @Test func streamEscapedQuotes() {
        var p = CSVParser(options: .init(escape: UInt8(ascii: "\\")))
        var out: [UInt8] = []
        assertRead(&p, "\"fo\\", &out, consumed: 4, written: 2, .inputEmpty)
        #expect(out == Array("fo".utf8))
        assertRead(&p, "\"o", &out, consumed: 2, written: 2, .inputEmpty)
        #expect(out == Array("fo\"o".utf8))
        assertRead(&p, "", &out, consumed: 0, written: 0, .field(recordEnd: true))
        assertRead(&p, "", &out, consumed: 0, written: 0, .end)
    }

    /// `stream_empty_output`, without the empty-output-buffer step: output
    /// buffers grow here, so there is no `OutputFull`.
    @Test func streamEmptyOutput() {
        var p = CSVParser()
        var out: [UInt8] = []
        assertRead(&p, "foo,bar", &out, consumed: 4, written: 3, .field(recordEnd: false))
        #expect(out == Array("foo".utf8))
        out = []
        assertRead(&p, "bar", &out, consumed: 3, written: 3, .inputEmpty)
        #expect(out == Array("bar".utf8))
        assertRead(&p, "", &out, consumed: 0, written: 0, .field(recordEnd: true))
        assertRead(&p, "", &out, consumed: 0, written: 0, .end)
    }

    @Test func resetWorks() {
        var p = CSVParser()
        var out: [UInt8] = []
        assertRead(&p, "\"foo", &out, consumed: 4, written: 3, .inputEmpty)
        #expect(out == Array("foo".utf8))

        // Without the reset, the parser would still be inside a quoted field.
        p.reset()
        out = []
        assertRead(&p, "\"\"bar\"", &out, consumed: 6, written: 4, .inputEmpty)
        #expect(out == Array("bar\"".utf8))
    }

    @Test func lineNumbers() {
        var p = CSVParser()
        var out: [UInt8] = []
        #expect(p.line == 1)
        assertRead(&p, "\n\n\n\n", &out, consumed: 4, written: 0, .inputEmpty)
        #expect(p.line == 5)
        assertRead(&p, "foo,", &out, consumed: 4, written: 3, .field(recordEnd: false))
        #expect(p.line == 5)
        out = []
        assertRead(&p, "bar\n", &out, consumed: 4, written: 3, .field(recordEnd: true))
        #expect(p.line == 6)
        assertRead(&p, "", &out, consumed: 0, written: 0, .end)
        #expect(p.line == 6)
    }

    /// `assert_read_record!`: one `readRecord` call.
    func assertReadRecord(
        _ parser: inout CSVParser, _ input: ArraySlice<UInt8>,
        _ output: inout [UInt8], _ ends: inout [Int],
        consumed: Int, written: Int, endsWritten: Int,
        _ expected: CSVParser.ReadRecordResult,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let (outBefore, endsBefore) = (output.count, ends.count)
        let (result, nin) = parser.readRecord(input, into: &output, ends: &ends)
        #expect(result == expected, "result", sourceLocation: sourceLocation)
        #expect(nin == consumed, "input", sourceLocation: sourceLocation)
        #expect(output.count - outBefore == written, "output", sourceLocation: sourceLocation)
        #expect(ends.count - endsBefore == endsWritten, "ends", sourceLocation: sourceLocation)
    }

    @Test func streamRecord() {
        var input = Array("foo,bar\nbaz".utf8)[...]
        var out: [UInt8] = []
        var ends: [Int] = []
        var p = CSVParser()

        assertReadRecord(&p, input, &out, &ends, consumed: 8, written: 6, endsWritten: 2, .record)
        #expect(ends == [3, 6])
        input = input.dropFirst(8)
        out = []
        ends = []

        assertReadRecord(&p, input, &out, &ends, consumed: 3, written: 3, endsWritten: 0, .inputEmpty)
        input = input.dropFirst(3)

        assertReadRecord(&p, input, &out, &ends, consumed: 0, written: 0, endsWritten: 1, .record)
        #expect(ends == [3])

        assertReadRecord(&p, input, &out, &ends, consumed: 0, written: 0, endsWritten: 0, .end)
    }

    @Test func resetInputPartial() {
        let input = Array("foo,bar\nbaz".utf8)
        var out: [UInt8] = []
        var ends: [Int] = []
        var p = CSVParser()

        assertReadRecord(&p, input[...], &out, &ends, consumed: 8, written: 6, endsWritten: 2, .record)

        // Try to read an incomplete record.
        let (result, _) = p.readRecord(input[8...], into: &out, ends: &ends)
        #expect(result == .inputEmpty)

        p.reset()
        out = []
        ends = []
        let (again, _) = p.readRecord(Array("baz,raz\n".utf8), into: &out, ends: &ends)
        #expect(again == .record)
        #expect(ends.first == 3)
    }

    // Added: a record split across many one-byte chunks parses the same as
    // one buffer, which is what the high-level reader relies on.
    @Test(arguments: parseCases)
    func oneByteChunks(_ c: ParseCase) {
        var p = CSVParser(options: c.options)
        var rows: Rows = []
        var record: [UInt8] = []
        var ends: [Int] = []
        let data = Array(c.data.utf8)
        var i = 0
        // The BOM is only recognised when it arrives in one piece.
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            _ = p.readRecord(data[0..<3], into: &record, ends: &ends)
            i = 3
        }
        loop: while true {
            let chunk = i < data.count ? data[i..<(i + 1)] : data[data.count...]
            let (result, consumed) = p.readRecord(chunk, into: &record, ends: &ends)
            i += consumed
            switch result {
            case .inputEmpty: continue
            case .record:
                var start = 0
                rows.append(ends.map { end in
                    defer { start = end }
                    return String(decoding: record[start..<end], as: UTF8.self)
                })
                record = []
                ends = []
            case .end: break loop
            }
        }
        #expect(rows == c.expected)
    }
}
