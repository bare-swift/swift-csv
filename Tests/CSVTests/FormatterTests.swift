// SPDX-License-Identifier: Apache-2.0
// Port of csv-core 0.1.12 src/writer.rs tests.

import Testing
@testable import CSV

/// Runs one formatter step and returns what it appended.
private func step(_ out: inout [UInt8], _ body: (inout [UInt8]) -> Void) -> String {
    let before = out.count
    body(&out)
    return String(decoding: out[before...], as: UTF8.self)
}

private func quoted(_ s: String, doubleQuote: Bool = true) -> String {
    var out: [UInt8] = []
    CSVFormatter.quote(Array(s.utf8), into: &out, doubleQuote: doubleQuote)
    return String(decoding: out, as: UTF8.self)
}

@Suite("CSVFormatter (csv-core src/writer.rs)")
struct FormatterTests {
    @Test func writerOneField() {
        var w = CSVFormatter()
        var out: [UInt8] = []
        #expect(step(&out) { w.field(Array("abc".utf8), into: &$0) } == "abc")
        #expect(step(&out) { w.finish(into: &$0) } == "")
    }

    @Test func writerOneEmptyFieldTerminator() {
        var w = CSVFormatter()
        var out: [UInt8] = []
        #expect(step(&out) { w.field([], into: &$0) } == "")
        #expect(step(&out) { w.terminator(into: &$0) } == "\"\"\n")
        #expect(step(&out) { w.finish(into: &$0) } == "")
    }

    @Test func writerOneEmptyFieldFinish() {
        var w = CSVFormatter()
        var out: [UInt8] = []
        #expect(step(&out) { w.field([], into: &$0) } == "")
        #expect(step(&out) { w.finish(into: &$0) } == "\"\"")
    }

    @Test func writerManyOneEmptyFieldFinish() {
        var w = CSVFormatter()
        var out: [UInt8] = []
        #expect(step(&out) { w.field([], into: &$0) } == "")
        #expect(step(&out) { w.terminator(into: &$0) } == "\"\"\n")
        #expect(step(&out) { w.field([], into: &$0) } == "")
        #expect(step(&out) { w.finish(into: &$0) } == "\"\"")
    }

    @Test func writerManyOneEmptyFieldTerminator() {
        var w = CSVFormatter()
        var out: [UInt8] = []
        #expect(step(&out) { w.field([], into: &$0) } == "")
        #expect(step(&out) { w.terminator(into: &$0) } == "\"\"\n")
        #expect(step(&out) { w.field([], into: &$0) } == "")
        #expect(step(&out) { w.terminator(into: &$0) } == "\"\"\n")
        #expect(step(&out) { w.finish(into: &$0) } == "")
    }

    @Test func writerOneFieldQuote() {
        var w = CSVFormatter()
        var out: [UInt8] = []
        #expect(step(&out) { w.field(Array("a\"bc".utf8), into: &$0) } == "\"a\"\"bc")
        #expect(step(&out) { w.finish(into: &$0) } == "\"")
    }

    @Test func writerOneFieldStream() {
        var w = CSVFormatter()
        var out: [UInt8] = []
        #expect(step(&out) { w.field(Array("abc".utf8), into: &$0) } == "abc")
        #expect(step(&out) { w.field(Array("x".utf8), into: &$0) } == "x")
        #expect(step(&out) { w.finish(into: &$0) } == "")
    }

    @Test func writerOneFieldStreamQuote() {
        var w = CSVFormatter()
        var out: [UInt8] = []
        #expect(step(&out) { w.field(Array("abc\"".utf8), into: &$0) } == "\"abc\"\"")
        #expect(step(&out) { w.field(Array("x".utf8), into: &$0) } == "x")
        #expect(step(&out) { w.finish(into: &$0) } == "\"")
    }

    @Test func writerTwoFields() {
        var w = CSVFormatter()
        var out: [UInt8] = []
        #expect(step(&out) { w.field(Array("abc".utf8), into: &$0) } == "abc")
        #expect(step(&out) { w.delimiter(into: &$0) } == ",")
        #expect(step(&out) { w.field(Array("yz".utf8), into: &$0) } == "yz")
        #expect(step(&out) { w.finish(into: &$0) } == "")
        #expect(String(decoding: out, as: UTF8.self) == "abc,yz")
    }

    @Test func writerTwoFieldsNonNumeric() {
        var w = CSVFormatter(options: .init(quoteStyle: .nonNumeric))
        var out: [UInt8] = []
        #expect(step(&out) { w.field(Array("abc".utf8), into: &$0) } == "\"abc")
        #expect(step(&out) { w.delimiter(into: &$0) } == "\",")
        #expect(step(&out) { w.field(Array("5.2".utf8), into: &$0) } == "5.2")
        #expect(step(&out) { w.delimiter(into: &$0) } == ",")
        #expect(step(&out) { w.field(Array("98".utf8), into: &$0) } == "98")
        #expect(step(&out) { w.finish(into: &$0) } == "")
        #expect(String(decoding: out, as: UTF8.self) == "\"abc\",5.2,98")
    }

    @Test func writerTwoFieldsQuote() {
        var w = CSVFormatter()
        var out: [UInt8] = []
        #expect(step(&out) { w.field(Array("a,bc".utf8), into: &$0) } == "\"a,bc")
        #expect(step(&out) { w.delimiter(into: &$0) } == "\",")
        #expect(step(&out) { w.field(Array("\nz".utf8), into: &$0) } == "\"\nz")
        #expect(step(&out) { w.finish(into: &$0) } == "\"")
        #expect(String(decoding: out, as: UTF8.self) == "\"a,bc\",\"\nz\"")
    }

    @Test func writerTwoFieldsTwoRecords() {
        var w = CSVFormatter()
        var out: [UInt8] = []
        #expect(step(&out) { w.field(Array("abc".utf8), into: &$0) } == "abc")
        #expect(step(&out) { w.delimiter(into: &$0) } == ",")
        #expect(step(&out) { w.field(Array("yz".utf8), into: &$0) } == "yz")
        #expect(step(&out) { w.terminator(into: &$0) } == "\n")
        #expect(step(&out) { w.field(Array("foo".utf8), into: &$0) } == "foo")
        #expect(step(&out) { w.delimiter(into: &$0) } == ",")
        #expect(step(&out) { w.field(Array("quux".utf8), into: &$0) } == "quux")
        #expect(step(&out) { w.finish(into: &$0) } == "")
        #expect(String(decoding: out, as: UTF8.self) == "abc,yz\nfoo,quux")
    }

    @Test func writerTwoFieldsTwoRecordsQuote() {
        var w = CSVFormatter()
        var out: [UInt8] = []
        #expect(step(&out) { w.field(Array("a,bc".utf8), into: &$0) } == "\"a,bc")
        #expect(step(&out) { w.delimiter(into: &$0) } == "\",")
        #expect(step(&out) { w.field(Array("\nz".utf8), into: &$0) } == "\"\nz")
        #expect(step(&out) { w.terminator(into: &$0) } == "\"\n")
        #expect(step(&out) { w.field(Array("f\"oo".utf8), into: &$0) } == "\"f\"\"oo")
        #expect(step(&out) { w.delimiter(into: &$0) } == "\",")
        #expect(step(&out) { w.field(Array("quux,".utf8), into: &$0) } == "\"quux,")
        #expect(step(&out) { w.finish(into: &$0) } == "\"")
        #expect(String(decoding: out, as: UTF8.self) == "\"a,bc\",\"\nz\"\n\"f\"\"oo\",\"quux,\"")
    }

    @Test func quoteEmpty() { #expect(quoted("") == "") }
    @Test func quoteNoQuotes() { #expect(quoted("foobar") == "foobar") }
    @Test func quoteOneQuote() { #expect(quoted("\"") == #""""#) }
    @Test func quoteTwoQuotes() { #expect(quoted("\"\"") == #""""""#) }
    @Test func quoteEscapedOne() { #expect(quoted("\"", doubleQuote: false) == #"\""#) }
    @Test func quoteEscapedTwo() { #expect(quoted("\"\"", doubleQuote: false) == #"\"\""#) }
    @Test func quoteMisc() {
        #expect(quoted(#"foo "bar" baz "quux"?"#) == #"foo ""bar"" baz ""quux""?"#)
    }

    @Test func commentCharIsAutomaticallyQuoted() {
        var w = CSVFormatter(options: .init(comment: UInt8(ascii: "#")))
        var out: [UInt8] = []
        #expect(step(&out) { w.field(Array("# abc".utf8), into: &$0) } == "\"# abc")
        #expect(step(&out) { w.finish(into: &$0) } == "\"")
    }

    // Added: the number grammar behind `.nonNumeric`, checked against what
    // Rust's `str::parse::<f64>()` and `::<i128>()` accept.
    @Test func nonNumericGrammar() {
        let numbers = [
            "0", "98", "-1", "+1", "5.2", ".5", "3.", "1e5", "1E5", "1e+5", "1e-5",
            "1.e5", "-.5e3", "inf", "-inf", "+Infinity", "NaN", "nan", "-NaN",
            "170141183460469231731687303715884105728", "00",
        ]
        for n in numbers {
            #expect(!CSVFormatter.isNonNumeric(Array(n.utf8)), "\(n) is a number")
        }
        let words = [
            "", "abc", "-", "+", ".", "e5", ".e5", "1e", "1e+", "1.2.3", " 1", "1 ",
            "0x10", "1_000", "infinit", "nana", "1,5", "\u{0661}", "５",
        ]
        for w in words {
            #expect(CSVFormatter.isNonNumeric(Array(w.utf8)), "\(w) is not a number")
        }
        #expect(CSVFormatter.isNonNumeric([0xFF]))
    }

    // Added: the bytes that force quoting for each terminator.
    @Test func specialBytes() {
        let lf = CSVFormatter()
        #expect(lf.isSpecialByte(UInt8(ascii: "\r")) && lf.isSpecialByte(UInt8(ascii: "\n")))
        let z = CSVFormatter(options: .init(terminator: .byte(UInt8(ascii: "z"))))
        #expect(z.isSpecialByte(UInt8(ascii: "z")))
        #expect(!z.isSpecialByte(UInt8(ascii: "\n")))
        let esc = CSVFormatter(options: .init(doubleQuote: false))
        #expect(esc.isSpecialByte(UInt8(ascii: "\\")))
        #expect(!lf.isSpecialByte(UInt8(ascii: "\\")))
    }
}
