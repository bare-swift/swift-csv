// SPDX-License-Identifier: Apache-2.0
// Port of csv 1.3.1 src/writer.rs tests (those without serde or io::Write).

import Testing
@testable import CSV

@Suite("CSVWriter (csv src/writer.rs)")
struct WriterTests {
    @Test func oneRecord() throws {
        var w = CSVWriter()
        try w.writeRecord(["a", "b", "c"])
        #expect(w.string == "a,b,c\n")
    }

    @Test func oneStringRecord() throws {
        var w = CSVWriter()
        try w.writeRecord(StringRecord(["a", "b", "c"]))
        #expect(w.string == "a,b,c\n")
    }

    @Test func oneByteRecord() throws {
        var w = CSVWriter()
        try w.writeRecord(ByteRecord(["a", "b", "c"]))
        #expect(w.string == "a,b,c\n")
    }

    @Test func oneEmptyRecord() throws {
        var w = CSVWriter()
        try w.writeRecord([""])
        #expect(w.string == "\"\"\n")
    }

    @Test func rawOneEmptyRecord() throws {
        var w = CSVWriter()
        try w.writeRecord(ByteRecord([""]))
        #expect(w.string == "\"\"\n")
    }

    @Test func twoEmptyRecords() throws {
        var w = CSVWriter()
        try w.writeRecord([""])
        try w.writeRecord([""])
        #expect(w.string == "\"\"\n\"\"\n")
    }

    @Test func rawTwoEmptyRecords() throws {
        var w = CSVWriter()
        try w.writeRecord(ByteRecord([""]))
        try w.writeRecord(ByteRecord([""]))
        #expect(w.string == "\"\"\n\"\"\n")
    }

    @Test func unequalRecordsBad() throws {
        var w = CSVWriter()
        try w.writeRecord(ByteRecord(["a", "b", "c"]))
        #expect(throws: CSVError.unequalLengths(position: nil, expectedLength: 3, length: 1)) {
            try w.writeRecord(ByteRecord(["a"]))
        }
    }

    @Test func rawUnequalRecordsBad() throws {
        var w = CSVWriter()
        try w.writeRecord(["a", "b", "c"])
        #expect(throws: CSVError.unequalLengths(position: nil, expectedLength: 3, length: 1)) {
            try w.writeRecord(["a"])
        }
    }

    @Test func unequalRecordsOk() throws {
        var w = CSVWriter(options: .init(flexible: true))
        try w.writeRecord(ByteRecord(["a", "b", "c"]))
        try w.writeRecord(ByteRecord(["a"]))
        #expect(w.string == "a,b,c\na\n")
    }

    @Test func rawUnequalRecordsOk() throws {
        var w = CSVWriter(options: .init(flexible: true))
        try w.writeRecord(["a", "b", "c"])
        try w.writeRecord(["a"])
        #expect(w.string == "a,b,c\na\n")
    }

    @Test func commentCharIsAutomaticallyQuoted() throws {
        var w = CSVWriter(options: .init(comment: UInt8(ascii: "#")))
        try w.writeRecord(["# comment", "another"])
        #expect(w.string == "\"# comment\",another\n")
    }

    // From the `Writer::write_field` doc example.
    @Test func writeFieldDocExample() throws {
        var w = CSVWriter()
        w.writeField("a")
        w.writeField("b")
        w.writeField("c")
        try w.endRecord()
        w.writeField("x")
        w.writeField("y")
        w.writeField("z")
        try w.endRecord()
        #expect(w.string == "a,b,c\nx,y,z\n")
    }

    // Added: quoting styles, CRLF and escapes.
    @Test func dialects() throws {
        var always = CSVWriter(options: .init(terminator: .crlf, quoteStyle: .always))
        try always.writeRecord(["a", "1"])
        #expect(always.string == "\"a\",\"1\"\r\n")

        var never = CSVWriter(options: .init(quoteStyle: .never))
        try never.writeRecord(["a,b", "c"])
        #expect(never.string == "a,b,c\n")

        var nonNumeric = CSVWriter(options: .init(quoteStyle: .nonNumeric))
        try nonNumeric.writeRecord(["x", "1.5", "-2", "NaN", ""])
        #expect(nonNumeric.string == "\"x\",1.5,-2,NaN,\"\"\n")

        var escaped = CSVWriter(options: .init(doubleQuote: false))
        try escaped.writeRecord(["say \"hi\"", "a\\b"])
        #expect(escaped.string == "\"say \\\"hi\\\"\",\"a\\b\"\n")

        var tabs = CSVWriter(options: .init(delimiter: UInt8(ascii: "\t")))
        try tabs.writeRecord(["a b", "c\td"])
        #expect(tabs.string == "a b\t\"c\td\"\n")
    }

    // Added: a field left open by writeField is closed by finish().
    @Test func finishClosesQuotedField() {
        var w = CSVWriter()
        w.writeField("a")
        w.writeField("b,c")
        w.finish()
        #expect(w.string == "a,\"b,c\"")
    }

    // Added: whatever the writer emits, the reader reads back.
    @Test func roundTrip() throws {
        let rows: [[String]] = [
            ["plain", "with,comma", "with \"quote\"", "multi\nline", ""],
            ["\r", "  spaced  ", "#hash", "é😀", "\"\""],
            ["", "", "", "", ""],
        ]
        for terminator in [CSVTerminator.byte(UInt8(ascii: "\n")), .crlf] {
            var w = CSVWriter(options: .init(terminator: terminator, comment: UInt8(ascii: "#")))
            for row in rows { try w.writeRecord(row) }
            var r = CSVReader(w.bytes, options: .init(comment: UInt8(ascii: "#"), hasHeaders: false))
            var got: [[String]] = []
            while let record = try r.readRecord() { got.append(Array(record)) }
            #expect(got == rows)
        }
    }
}
