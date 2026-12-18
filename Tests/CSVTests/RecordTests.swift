// SPDX-License-Identifier: Apache-2.0
// Port of csv 1.3.1 src/byte_record.rs and src/string_record.rs tests.

import Testing
@testable import CSV

private func b(_ s: String) -> ArraySlice<UInt8> { Array(s.utf8)[...] }

private func utf8Error(_ record: ByteRecord) -> (field: Int, validUpTo: Int)? {
    do {
        _ = try StringRecord(validating: record)
        return nil
    } catch {
        if case let .invalidUTF8(nil, field, valid) = error { return (field, valid) }
        Issue.record("unexpected error \(error)")
        return nil
    }
}

@Suite("ByteRecord (csv src/byte_record.rs)")
struct ByteRecordTests {
    @Test func record1() {
        var rec = ByteRecord()
        rec.append(b("foo"))
        #expect(rec.count == 1)
        #expect(rec.first == b("foo"))
        #expect(rec.indices.contains(1) == false)
    }

    @Test func record2() {
        var rec = ByteRecord()
        rec.append(b("foo"))
        rec.append(b("quux"))
        #expect(rec.count == 2)
        #expect(rec[0] == b("foo"))
        #expect(rec[1] == b("quux"))
    }

    @Test func emptyRecord() {
        let rec = ByteRecord()
        #expect(rec.isEmpty)
        #expect(rec.first == nil)
    }

    @Test func trimWhitespaceOnly() {
        var rec = ByteRecord(fields: [Array(" \t\n\r\u{0C}".utf8)])
        rec.trim()
        #expect(rec[0] == b(""))
    }

    @Test func trimFront() {
        var rec = ByteRecord([" abc"])
        rec.trim()
        #expect(rec[0] == b("abc"))
        rec = ByteRecord([" abc", "  xyz"])
        rec.trim()
        #expect(Array(rec) == [b("abc"), b("xyz")])
    }

    @Test func trimBack() {
        var rec = ByteRecord(["abc "])
        rec.trim()
        #expect(rec[0] == b("abc"))
        rec = ByteRecord(["abc ", "xyz  "])
        rec.trim()
        #expect(Array(rec) == [b("abc"), b("xyz")])
    }

    @Test func trimBoth() {
        var rec = ByteRecord([" abc "])
        rec.trim()
        #expect(rec[0] == b("abc"))
        rec = ByteRecord([" abc ", "  xyz  "])
        rec.trim()
        #expect(Array(rec) == [b("abc"), b("xyz")])
    }

    @Test func trimDoesNotPanicOnEmptyRecords() {
        var rec = ByteRecord([""])
        rec.trim()
        #expect(Array(rec) == [b("")])
        rec = ByteRecord(["", ""])
        rec.trim()
        #expect(Array(rec) == [b(""), b("")])
        rec = ByteRecord()
        rec.trim()
        #expect(rec.isEmpty)
    }

    // Added: \x0B is not ASCII whitespace for Rust's `is_ascii_whitespace`.
    @Test func trimKeepsVerticalTab() {
        var rec = ByteRecord(["\u{0B}a\u{0B}"])
        rec.trim()
        #expect(rec[0] == b("\u{0B}a\u{0B}"))
    }

    @Test func emptyField1() {
        var rec = ByteRecord()
        rec.append(b(""))
        #expect(rec.count == 1)
        #expect(rec[0] == b(""))
    }

    @Test func emptyField2() {
        var rec = ByteRecord()
        rec.append(b(""))
        rec.append(b(""))
        #expect(Array(rec) == [b(""), b("")])
    }

    @Test func emptySurround1() {
        let rec = ByteRecord(["foo", "", "quux"])
        #expect(Array(rec) == [b("foo"), b(""), b("quux")])
    }

    @Test func emptySurround2() {
        let rec = ByteRecord(["foo", "", "quux", ""])
        #expect(Array(rec) == [b("foo"), b(""), b("quux"), b("")])
    }

    @Test func utf8Errors() {
        func check(_ fields: [[UInt8]], _ field: Int, _ valid: Int, sourceLocation: SourceLocation = #_sourceLocation) {
            let err = utf8Error(ByteRecord(fields: fields))
            #expect(err?.field == field, sourceLocation: sourceLocation)
            #expect(err?.validUpTo == valid, sourceLocation: sourceLocation)
        }
        // utf8_error_1 ... utf8_error_6
        check([Array("foo".utf8), [0x62, 0xFF, 0x61, 0x72]], 1, 1)
        check([[0xFF]], 0, 0)
        check([[0x61, 0xFF]], 0, 1)
        check([[0x61], [0x62], [0x63], [0x64], [0x78, 0x79, 0x7A, 0xFF]], 4, 3)
        check([[0x61], [0x62], [0x63], [0x64], [0xFF, 0x78, 0x79, 0x7A]], 4, 0)
        // A field that is invalid on its own, though the concatenation is valid.
        check([[0x61, 0xC9], [0x91, 0x62]], 0, 1)
    }

    @Test func utf8ClearOk() {
        var rec = ByteRecord(fields: [[0xFF]])
        #expect(utf8Error(rec) != nil)
        rec.removeAll()
        #expect(utf8Error(rec) == nil)
    }

    // Added: Rust's `from_utf8` rules for overlong forms, surrogates and
    // values past U+10FFFF.
    @Test func utf8Boundaries() {
        #expect(utf8ValidUpTo([0xC0, 0x80][...]) == 0)
        #expect(utf8ValidUpTo([0xE0, 0x80, 0x80][...]) == 0)
        #expect(utf8ValidUpTo([0x61, 0xED, 0xA0, 0x80][...]) == 1)
        #expect(utf8ValidUpTo([0xF4, 0x90, 0x80, 0x80][...]) == 0)
        #expect(utf8ValidUpTo([0xF0, 0x9F, 0x98][...]) == 0)
        #expect(utf8ValidUpTo(Array("é😀ü".utf8)[...]) == nil)
    }

    @Test func iter() {
        let data = ["foo", "bar", "baz", "quux", "wat"]
        let rec = ByteRecord(data)
        #expect(rec.map { String(decoding: $0, as: UTF8.self) } == data)
        #expect(rec.reversed().map { String(decoding: $0, as: UTF8.self) } == data.reversed())
    }

    @Test func eqFieldBoundaries() {
        #expect(ByteRecord(["12", "34"]) != ByteRecord(["123", "4"]))
    }

    @Test func eqRecordLen() {
        #expect(ByteRecord(["12", "34", "56"]) != ByteRecord(["12", "34"]))
    }
}

@Suite("StringRecord (csv src/string_record.rs)")
struct StringRecordTests {
    @Test func trimFront() {
        var rec = StringRecord([" abc"])
        rec.trim()
        #expect(rec[0] == "abc")
        rec = StringRecord([" abc", "  xyz"])
        rec.trim()
        #expect(Array(rec) == ["abc", "xyz"])
    }

    @Test func trimBack() {
        var rec = StringRecord(["abc "])
        rec.trim()
        #expect(rec[0] == "abc")
        rec = StringRecord(["abc ", "xyz  "])
        rec.trim()
        #expect(Array(rec) == ["abc", "xyz"])
    }

    @Test func trimBoth() {
        var rec = StringRecord([" abc "])
        rec.trim()
        #expect(rec[0] == "abc")
        rec = StringRecord([" abc ", "  xyz  "])
        rec.trim()
        #expect(Array(rec) == ["abc", "xyz"])
    }

    @Test func trimDoesNotPanicOnEmptyRecords() {
        var rec = StringRecord([""])
        rec.trim()
        #expect(Array(rec) == [""])
        rec = StringRecord(["", ""])
        rec.trim()
        #expect(Array(rec) == ["", ""])
        rec = StringRecord()
        rec.trim()
        #expect(rec.isEmpty)
    }

    @Test func trimWhitespaceOnly() {
        var rec = StringRecord([
            "\u{0009}\u{000A}\u{000B}\u{000C}\u{000D}\u{0020}\u{0085}\u{00A0}\u{1680}\u{2000}\u{2001}\u{2002}\u{2003}\u{2004}\u{2005}\u{2006}\u{2007}\u{2008}\u{2009}\u{200A}\u{2028}\u{2029}\u{202F}\u{205F}\u{3000}",
        ])
        rec.trim()
        #expect(rec[0] == "")
    }

    @Test func eqFieldBoundaries() {
        #expect(StringRecord(["12", "34"]) != StringRecord(["123", "4"]))
    }

    @Test func eqRecordLen() {
        #expect(StringRecord(["12", "34", "56"]) != StringRecord(["12", "34"]))
    }
}
