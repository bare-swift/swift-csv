// SPDX-License-Identifier: Apache-2.0
// Port of csv 1.3.1 src/reader.rs tests.

import Testing
@testable import CSV

private func s(_ bytes: ArraySlice<UInt8>) -> String {
    String(decoding: bytes, as: UTF8.self)
}

private func newpos(_ byte: Int, _ line: Int, _ record: Int) -> CSVPosition {
    CSVPosition(byte: byte, line: line, record: record)
}

private func reader(_ data: String, _ change: (inout CSVReader.Options) -> Void = { _ in }) -> CSVReader {
    var o = CSVReader.Options()
    change(&o)
    return CSVReader(data, options: o)
}

private func reader(bytes data: [UInt8], _ change: (inout CSVReader.Options) -> Void = { _ in }) -> CSVReader {
    var o = CSVReader.Options()
    change(&o)
    return CSVReader(data, options: o)
}

@Suite("CSVReader (csv src/reader.rs)")
struct ReaderTests {
    @Test func readByteRecord() throws {
        var rdr = reader("foo,\"b,ar\",baz\nabc,mno,xyz") { $0.hasHeaders = false }

        let rec = try #require(try rdr.readByteRecord())
        #expect(rec.map(s) == ["foo", "b,ar", "baz"])

        let rec2 = try #require(try rdr.readByteRecord())
        #expect(rec2.map(s) == ["abc", "mno", "xyz"])

        #expect(try rdr.readByteRecord() == nil)
    }

    @Test func readTrimmedRecordsAndHeaders() throws {
        var rdr = reader("foo,  bar,\tbaz\n  1,  2,  3\n1\t,\t,3\t\t") {
            $0.hasHeaders = true
            $0.trim = .all
        }
        let rec = try #require(try rdr.readByteRecord())
        #expect(rec.map(s) == ["1", "2", "3"])
        let rec2 = try #require(try rdr.readRecord())
        #expect(Array(rec2) == ["1", "", "3"])
        let headers = try rdr.headers()
        #expect(Array(headers) == ["foo", "bar", "baz"])
    }

    @Test func readTrimmedHeader() throws {
        var rdr = reader("foo,  bar,\tbaz\n  1,  2,  3\n1\t,\t,3\t\t") {
            $0.hasHeaders = true
            $0.trim = .headers
        }
        let rec = try #require(try rdr.readByteRecord())
        #expect(rec.map(s) == ["  1", "  2", "  3"])
        #expect(Array(try rdr.headers()) == ["foo", "bar", "baz"])
    }

    @Test func readTrimmedHeaderInvalidUTF8() throws {
        let data: [UInt8] = Array("foo,  b".utf8) + [0xFF] + Array("ar,\tbaz\na,b,c\nd,e,f".utf8)
        var rdr = reader(bytes: data) {
            $0.hasHeaders = true
            $0.trim = .headers
        }
        // Force the headers to be read.
        _ = try? rdr.readRecord()

        let headers = try rdr.byteHeaders()
        #expect(Array(headers) == [Array("foo".utf8)[...], [0x62, 0xFF, 0x61, 0x72][...], Array("baz".utf8)[...]])

        #expect(throws: CSVError.invalidUTF8(position: newpos(0, 1, 0), field: 1, validUpTo: 3)) {
            try rdr.headers()
        }
    }

    @Test func readTrimmedRecords() throws {
        var rdr = reader("foo,  bar,\tbaz\n  1,  2,  3\n1\t,\t,3\t\t") {
            $0.hasHeaders = true
            $0.trim = .fields
        }
        let rec = try #require(try rdr.readByteRecord())
        #expect(rec.map(s) == ["1", "2", "3"])
        #expect(Array(try rdr.headers()) == ["foo", "  bar", "\tbaz"])
    }

    @Test func readTrimmedRecordsWithoutHeaders() throws {
        var rdr = reader("a1, b1\t,\t c1\t\n") {
            $0.hasHeaders = false
            $0.trim = .all
        }
        let rec = try #require(try rdr.readByteRecord())
        #expect(rec.map(s) == ["a1", "b1", "c1"])
    }

    @Test func readRecordUnequalFails() throws {
        var rdr = reader("foo\nbar,baz") { $0.hasHeaders = false }
        let rec = try #require(try rdr.readByteRecord())
        #expect(rec.map(s) == ["foo"])

        #expect(throws: CSVError.unequalLengths(position: newpos(4, 2, 1), expectedLength: 1, length: 2)) {
            try rdr.readByteRecord()
        }
    }

    @Test func readRecordUnequalOk() throws {
        var rdr = reader("foo\nbar,baz") {
            $0.hasHeaders = false
            $0.flexible = true
        }
        #expect(try rdr.readByteRecord()?.map(s) == ["foo"])
        #expect(try rdr.readByteRecord()?.map(s) == ["bar", "baz"])
        #expect(try rdr.readByteRecord() == nil)
    }

    // Even after a CSV error, reading can continue.
    @Test func readRecordUnequalContinue() throws {
        var rdr = reader("foo\nbar,baz\nquux") { $0.hasHeaders = false }
        #expect(try rdr.readByteRecord()?.map(s) == ["foo"])
        #expect(throws: CSVError.unequalLengths(position: newpos(4, 2, 1), expectedLength: 1, length: 2)) {
            try rdr.readByteRecord()
        }
        #expect(try rdr.readByteRecord()?.map(s) == ["quux"])
        #expect(try rdr.readByteRecord() == nil)
    }

    @Test func readRecordHeaders() throws {
        var rdr = reader("foo,bar,baz\na,b,c\nd,e,f") { $0.hasHeaders = true }
        let r1 = try #require(try rdr.readRecord())
        #expect(r1.count == 3 && r1[0] == "a")
        let r2 = try #require(try rdr.readRecord())
        #expect(r2.count == 3 && r2[0] == "d")
        #expect(try rdr.readRecord() == nil)

        #expect(try rdr.byteHeaders().map(s) == ["foo", "bar", "baz"])
        #expect(Array(try rdr.headers()) == ["foo", "bar", "baz"])
    }

    @Test func readRecordHeadersInvalidUTF8() throws {
        let data: [UInt8] = Array("foo,b".utf8) + [0xFF] + Array("ar,baz\na,b,c\nd,e,f".utf8)
        var rdr = reader(bytes: data) { $0.hasHeaders = true }
        #expect(try rdr.readRecord()?[0] == "a")
        #expect(try rdr.readRecord()?[0] == "d")
        #expect(try rdr.readRecord() == nil)

        // The headers can be read as bytes, but not as strings.
        let headers = try rdr.byteHeaders()
        #expect(Array(headers) == [Array("foo".utf8)[...], [0x62, 0xFF, 0x61, 0x72][...], Array("baz".utf8)[...]])
        #expect(throws: CSVError.invalidUTF8(position: newpos(0, 1, 0), field: 1, validUpTo: 1)) {
            try rdr.headers()
        }
    }

    @Test func readRecordNoHeadersBefore() throws {
        var rdr = reader("foo,bar,baz\na,b,c\nd,e,f") { $0.hasHeaders = false }
        #expect(Array(try rdr.headers()) == ["foo", "bar", "baz"])
        #expect(try rdr.readRecord()?[0] == "foo")
        #expect(try rdr.readRecord()?[0] == "a")
        #expect(try rdr.readRecord()?[0] == "d")
        #expect(try rdr.readRecord() == nil)
    }

    @Test func readRecordNoHeadersAfter() throws {
        var rdr = reader("foo,bar,baz\na,b,c\nd,e,f") { $0.hasHeaders = false }
        #expect(try rdr.readRecord()?[0] == "foo")
        #expect(try rdr.readRecord()?[0] == "a")
        #expect(try rdr.readRecord()?[0] == "d")
        #expect(try rdr.readRecord() == nil)
        #expect(Array(try rdr.headers()) == ["foo", "bar", "baz"])
    }

    @Test func seek() throws {
        var rdr = reader("foo,bar,baz\na,b,c\nd,e,f\ng,h,i")
        try rdr.seek(to: newpos(18, 3, 2))

        #expect(rdr.position.byte == 18)
        let r1 = try #require(try rdr.readRecord())
        #expect(r1.count == 3 && r1[0] == "d")

        #expect(rdr.position == newpos(24, 4, 3))
        let r2 = try #require(try rdr.readRecord())
        #expect(r2.count == 3 && r2[0] == "g")

        #expect(try rdr.readRecord() == nil)
    }

    // Headers can be read after seeking, even if they weren't read before.
    @Test func seekHeadersAfter() throws {
        var rdr = reader("foo,bar,baz\na,b,c\nd,e,f\ng,h,i")
        try rdr.seek(to: newpos(18, 3, 2))
        #expect(Array(try rdr.headers()) == ["foo", "bar", "baz"])
    }

    @Test func seekHeadersBeforeAfter() throws {
        var rdr = reader("foo,bar,baz\na,b,c\nd,e,f\ng,h,i")
        let headers = try rdr.headers()
        try rdr.seek(to: newpos(18, 3, 2))
        #expect(try rdr.headers() == headers)
    }

    // Seeking to the current offset does nothing, so headers still work.
    @Test func seekHeadersNoActualSeek() throws {
        var rdr = reader("foo,bar,baz\na,b,c\nd,e,f\ng,h,i")
        try rdr.seek(to: CSVPosition())
        #expect(try rdr.headers()[0] == "foo")
    }

    @Test func positionsNoHeaders() throws {
        var records = reader("a,b,c\nx,y,z") { $0.hasHeaders = false }.records()
        let p1 = try #require(try records.next()?.get().position)
        #expect(p1 == newpos(0, 1, 0))
        let p2 = try #require(try records.next()?.get().position)
        #expect(p2 == newpos(6, 2, 1))
    }

    @Test func positionsHeaders() throws {
        var records = reader("a,b,c\nx,y,z") { $0.hasHeaders = true }.records()
        let p1 = try #require(try records.next()?.get().position)
        #expect(p1 == newpos(6, 2, 1))
    }

    @Test func headersOnEmptyData() throws {
        var rdr = reader("")
        #expect(try rdr.byteHeaders().isEmpty)
    }

    @Test func noHeadersOnEmptyData() {
        let rdr = reader("") { $0.hasHeaders = false }
        #expect(Array(rdr.records()).isEmpty)
    }

    @Test func noHeadersOnEmptyDataAfterHeaders() throws {
        var rdr = reader("") { $0.hasHeaders = false }
        #expect(try rdr.headers().isEmpty)
        #expect(Array(rdr.records()).isEmpty)
    }

    // Added: the position example from the `Reader::position` docs.
    @Test func positionDocExample() {
        let data = "city,country,popcount\nBoston,United States,4628910\nConcord,United States,42695\n"
        var records = reader(data).records()
        var pos = CSVPosition()
        while true {
            let next = records.reader.position
            if records.next() == nil { break }
            pos = next
        }
        #expect(pos == newpos(51, 3, 2))
    }

    // Added: `isDone` and the error messages, which match the csv crate.
    @Test func doneAndMessages() throws {
        var rdr = reader("a\nb,c") { $0.hasHeaders = false }
        #expect(!rdr.isDone)
        _ = try rdr.readRecord()
        do {
            _ = try rdr.readRecord()
            Issue.record("expected an error")
        } catch {
            #expect(error.description
                == "CSV error: record 1 (line: 2, byte: 2): found record with 2 fields, but the previous record has 1 fields")
        }
        #expect(try rdr.readRecord() == nil)
        #expect(rdr.isDone)

        let utf8 = CSVError.invalidUTF8(position: newpos(0, 1, 0), field: 1, validUpTo: 3)
        #expect(utf8.description
            == "CSV parse error: record 0 (line 1, field: 1, byte: 0): invalid utf-8: invalid UTF-8 in field 1 near byte index 3")
        #expect(CSVError.unequalLengths(position: nil, expectedLength: 3, length: 1).description
            == "CSV error: found record with 1 fields, but the previous record has 3 fields")
    }

    // Added: a record whose fields are not valid UTF-8 is an error as a
    // string record and is still readable as bytes.
    @Test func invalidUTF8Record() throws {
        let data: [UInt8] = Array("h\na".utf8) + [0xFF] + Array("\nb".utf8)
        var rdr = reader(bytes: data)
        try rdr.headers()
        #expect(throws: CSVError.invalidUTF8(position: newpos(2, 2, 1), field: 0, validUpTo: 1)) {
            try rdr.readRecord()
        }
        #expect(try rdr.readRecord()?[0] == "b")

        var bytes = reader(bytes: data)
        #expect(try bytes.readByteRecord()?[0] == [0x61, 0xFF][...])
    }
}
