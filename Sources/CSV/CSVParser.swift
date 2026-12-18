// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Copyright (c) 2026 The bare-swift Project Authors.

/// A streaming, allocation-light CSV parser: the port of `csv_core::Reader`.
///
/// Feed it input in chunks of any size. It never fails and never looks back:
/// each call consumes some prefix of the input, appends unescaped field bytes
/// to your output buffer, and says whether a field or record ended.
///
/// Signal the end of the input by calling it with an empty buffer, and keep
/// calling until it returns `.end`.
///
/// ```swift
/// var parser = CSVParser()
/// var field: [UInt8] = []
/// var input = Array("a,\"b\"\"c\"\n".utf8)[...]
/// while true {
///     let (result, consumed) = parser.readField(input, into: &field)
///     input = input.dropFirst(consumed)
///     switch result {
///     case .inputEmpty: continue          // feed more input (or an empty buffer at EOF)
///     case .field(let recordEnd):
///         print(String(decoding: field, as: UTF8.self), recordEnd)
///         field.removeAll(keepingCapacity: true)
///     case .end: break
///     }
///     if result == .end { break }
/// }
/// ```
///
/// Unlike `csv_core`, the output buffer grows as needed, so there is no
/// "output full" result.
///
/// Internally the parser is a small DFA built from the same NFA as `csv_core`,
/// so it handles quotes, doubled quotes, escapes, comments and the three
/// line endings the same way, byte for byte.
public struct CSVParser: Sendable {
    /// The CSV dialect a ``CSVParser`` reads.
    public struct Options: Sendable, Hashable {
        /// The field delimiter. Default `,`.
        public var delimiter: UInt8
        /// The record terminator. Default ``CSVTerminator/crlf``, which
        /// accepts `\r`, `\n` and `\r\n`.
        public var terminator: CSVTerminator
        /// The quote byte. Default `"`.
        public var quote: UInt8
        /// An escape byte for quotes inside quoted fields, such as `\`.
        /// Default `nil` (no escape byte).
        public var escape: UInt8?
        /// Whether `""` inside a quoted field means one `"`. Default `true`.
        public var doubleQuote: Bool
        /// Whether quotes are special at all. Default `true`.
        public var quoting: Bool
        /// A byte that starts a comment line when it is the first byte of a
        /// record. Default `nil`.
        public var comment: UInt8?

        public init(
            delimiter: UInt8 = UInt8(ascii: ","),
            terminator: CSVTerminator = .crlf,
            quote: UInt8 = UInt8(ascii: "\""),
            escape: UInt8? = nil,
            doubleQuote: Bool = true,
            quoting: Bool = true,
            comment: UInt8? = nil
        ) {
            self.delimiter = delimiter
            self.terminator = terminator
            self.quote = quote
            self.escape = escape
            self.doubleQuote = doubleQuote
            self.quoting = quoting
            self.comment = comment
        }

        /// ASCII-delimited text: unit separator (`0x1F`) between fields and
        /// record separator (`0x1E`) between records.
        public static var ascii: Options {
            Options(delimiter: 0x1F, terminator: .byte(0x1E))
        }
    }

    /// What `readField(_:into:)` found.
    public enum ReadFieldResult: Sendable, Hashable {
        /// The input ran out before the field ended. Call again with more
        /// input, or with an empty buffer if there is none.
        case inputEmpty
        /// A field ended. `recordEnd` is `true` when it was the last field of
        /// its record.
        case field(recordEnd: Bool)
        /// All CSV data has been read. Only returned for an empty input.
        case end
    }

    /// What `readRecord(_:into:ends:)` found.
    public enum ReadRecordResult: Sendable, Hashable {
        /// The input ran out before the record ended. Call again with more
        /// input, or with an empty buffer if there is none.
        case inputEmpty
        /// A record ended.
        case record
        /// All CSV data has been read. Only returned for an empty input.
        case end
    }

    /// The dialect this parser reads.
    public let options: Options

    /// The current line number: 1 plus the number of `\n` bytes consumed.
    public var line: Int = 1

    // MARK: Machine state

    var useNFA = false
    private var nfaState: NFAState = .startRecord
    private var dfaState: Int = 0
    private var hasRead = false
    private var outputPos = 0
    private let dfa: DFA

    /// Creates a parser for the given dialect.
    public init(options: Options = Options()) {
        self.options = options
        self.dfa = DFA(options: options)
        self.dfaState = dfa.state(.startRecord)
    }

    /// Forgets all state, as if the parser had never been used. The line
    /// number goes back to 1.
    public mutating func reset() {
        dfaState = dfa.state(.startRecord)
        nfaState = .startRecord
        line = 1
        hasRead = false
        outputPos = 0
    }

    // MARK: Reading fields

    /// Parses at most one field from `input`, appending its unescaped bytes to
    /// `output`.
    ///
    /// - Returns: what was found, and how many bytes of `input` were consumed.
    ///   An empty `input` means the data has ended.
    public mutating func readField(
        _ input: ArraySlice<UInt8>,
        into output: inout [UInt8]
    ) -> (result: ReadFieldResult, consumed: Int) {
        input.withUnsafeBufferPointer { buffer in
            let (body, bom) = stripBOM(buffer)
            let (res, nin) = useNFA
                ? readFieldNFA(body, &output)
                : readFieldDFA(body, &output)
            hasRead = true
            return (res, nin + bom)
        }
    }

    /// Parses at most one field from `input`. Same as the `ArraySlice` overload.
    public mutating func readField(
        _ input: [UInt8],
        into output: inout [UInt8]
    ) -> (result: ReadFieldResult, consumed: Int) {
        readField(input[...], into: &output)
    }

    // MARK: Reading records

    /// Parses at most one record from `input`, appending the unescaped bytes
    /// of its fields to `output` and the end offset of each field to `ends`.
    ///
    /// The offsets in `ends` count from the first byte of the record, across
    /// calls: if a record spans three calls, its fields' offsets are as if the
    /// whole record had been written in one go. Clear `output` and `ends`
    /// after each `.record`.
    ///
    /// - Returns: what was found, and how many bytes of `input` were consumed.
    ///   An empty `input` means the data has ended.
    public mutating func readRecord(
        _ input: ArraySlice<UInt8>,
        into output: inout [UInt8],
        ends: inout [Int]
    ) -> (result: ReadRecordResult, consumed: Int) {
        input.withUnsafeBufferPointer { buffer in
            let (body, bom) = stripBOM(buffer)
            let (res, nin) = useNFA
                ? readRecordNFA(body, &output, &ends)
                : readRecordDFA(body, &output, &ends)
            hasRead = true
            return (res, nin + bom)
        }
    }

    /// Parses at most one record from `input`. See
    /// the `ArraySlice` overload.
    public mutating func readRecord(
        _ input: [UInt8],
        into output: inout [UInt8],
        ends: inout [Int]
    ) -> (result: ReadRecordResult, consumed: Int) {
        readRecord(input[...], into: &output, ends: &ends)
    }

    // MARK: Internals

    /// Skips a UTF-8 byte order mark at the very start of the data. As in
    /// `csv_core`, a BOM split across two calls is not recognised.
    private func stripBOM(
        _ input: UnsafeBufferPointer<UInt8>
    ) -> (UnsafeBufferPointer<UInt8>, Int) {
        if !hasRead, input.count >= 3,
           input[0] == 0xEF, input[1] == 0xBB, input[2] == 0xBF {
            return (UnsafeBufferPointer(rebasing: input[3...]), 3)
        }
        return (input, 0)
    }

    private mutating func readRecordDFA(
        _ input: UnsafeBufferPointer<UInt8>,
        _ output: inout [UInt8],
        _ ends: inout [Int]
    ) -> (ReadRecordResult, Int) {
        if input.isEmpty {
            let s = transitionFinalDFA(dfaState)
            let res = dfa.recordResult(s, isFinalTransition: true)
            dfaState = s
            if res == .record {
                ends.append(outputPos)
                outputPos = 0
            }
            return (res, 0)
        }
        var nin = 0
        var nout = 0
        var state = dfaState
        let count = input.count
        while nin < count {
            let b = input[nin]
            if b == 0x0A { line += 1 }
            let idx = state + Int(dfa.classes[Int(b)])
            state = Int(dfa.trans[idx])
            if dfa.hasOutput[idx] {
                output.append(b)
                nout += 1
            }
            nin += 1
            if state >= dfa.finalField {
                ends.append(outputPos + nout)
                if state > dfa.finalField { break }
            }
            if state == dfa.inField || state == dfa.inQuoted {
                // Bytes of class 0 never leave these states, so copy them in
                // bulk. As in csv_core, this does not count lines.
                let start = nin
                while nin < count && dfa.classes[Int(input[nin])] == 0 {
                    nin += 1
                }
                if nin > start {
                    output.append(contentsOf: UnsafeBufferPointer(rebasing: input[start..<nin]))
                    nout += nin - start
                }
            }
        }
        let res = dfa.recordResult(state, isFinalTransition: false)
        dfaState = state
        if res == .record {
            outputPos = 0
        } else {
            outputPos += nout
        }
        return (res, nin)
    }

    private mutating func readFieldDFA(
        _ input: UnsafeBufferPointer<UInt8>,
        _ output: inout [UInt8]
    ) -> (ReadFieldResult, Int) {
        if input.isEmpty {
            dfaState = transitionFinalDFA(dfaState)
            return (dfa.fieldResult(dfaState, isFinalTransition: true), 0)
        }
        var nin = 0
        var state = dfaState
        while nin < input.count {
            let b = input[nin]
            if b == 0x0A { line += 1 }
            let idx = state + Int(dfa.classes[Int(b)])
            state = Int(dfa.trans[idx])
            if dfa.hasOutput[idx] { output.append(b) }
            nin += 1
            if state >= dfa.finalField { break }
        }
        let res = dfa.fieldResult(state, isFinalTransition: false)
        dfaState = state
        return (res, nin)
    }

    private func transitionFinalDFA(_ state: Int) -> Int {
        // The start state doubles as the final "end" state.
        if state >= dfa.finalRecord || state == 0 {
            return dfa.state(.startRecord)
        }
        return dfa.state(.endRecord)
    }

    // The NFA path mirrors csv_core's debugging implementation. Like it, the
    // NFA does not count lines. It is used by the tests to check the DFA.

    private mutating func readRecordNFA(
        _ input: UnsafeBufferPointer<UInt8>,
        _ output: inout [UInt8],
        _ ends: inout [Int]
    ) -> (ReadRecordResult, Int) {
        if input.isEmpty {
            let s = transitionFinalNFA(nfaState)
            let res = ReadRecordResult(nfa: s)
            nfaState = s
            if res == .record {
                ends.append(outputPos)
                outputPos = 0
            }
            return (res, 0)
        }
        var nin = 0
        var nout = outputPos
        var state = nfaState
        while nin < input.count {
            let c = input[nin]
            let (s, action) = transitionNFA(state, c)
            switch action {
            case .copyToOutput:
                output.append(c)
                nout += 1
                nin += 1
            case .discard:
                nin += 1
            case .epsilon:
                break
            }
            state = s
            if state.isFieldFinal {
                ends.append(nout)
                if state != .endFieldDelim { break }
            }
        }
        let res = ReadRecordResult(nfa: state)
        nfaState = state
        outputPos = res == .record ? 0 : nout
        return (res, nin)
    }

    private mutating func readFieldNFA(
        _ input: UnsafeBufferPointer<UInt8>,
        _ output: inout [UInt8]
    ) -> (ReadFieldResult, Int) {
        if input.isEmpty {
            nfaState = transitionFinalNFA(nfaState)
            return (ReadFieldResult(nfa: nfaState), 0)
        }
        var nin = 0
        var state = nfaState
        while nin < input.count {
            let c = input[nin]
            let (s, action) = transitionNFA(state, c)
            switch action {
            case .copyToOutput:
                output.append(c)
                nin += 1
            case .discard:
                nin += 1
            case .epsilon:
                break
            }
            state = s
            if state.isFieldFinal { break }
        }
        nfaState = state
        return (ReadFieldResult(nfa: state), nin)
    }

    private func transitionFinalNFA(_ state: NFAState) -> NFAState {
        switch state {
        case .end, .startRecord, .endRecord, .inComment, .crlf:
            return .end
        case .startField, .endFieldDelim, .endFieldTerm, .inField,
             .inQuotedField, .inEscapedQuote, .inDoubleEscapedQuote,
             .inRecordTerm:
            return .endRecord
        }
    }

    fileprivate func transitionNFA(
        _ state: NFAState, _ c: UInt8
    ) -> (NFAState, NFAInputAction) {
        CSVParser.transitionNFA(options, state, c)
    }

    fileprivate static func transitionNFA(
        _ o: Options, _ state: NFAState, _ c: UInt8
    ) -> (NFAState, NFAInputAction) {
        switch state {
        case .end:
            return (.end, .epsilon)
        case .startRecord:
            if o.terminator.matches(c) {
                return (.startRecord, .discard)
            } else if o.comment == c {
                return (.inComment, .discard)
            } else {
                return (.startField, .epsilon)
            }
        case .endRecord:
            return (.startRecord, .epsilon)
        case .startField:
            if o.quoting && o.quote == c {
                return (.inQuotedField, .discard)
            } else if o.delimiter == c {
                return (.endFieldDelim, .discard)
            } else if o.terminator.matches(c) {
                return (.endFieldTerm, .epsilon)
            } else {
                return (.inField, .copyToOutput)
            }
        case .endFieldDelim:
            return (.startField, .epsilon)
        case .endFieldTerm:
            return (.inRecordTerm, .epsilon)
        case .inField:
            if o.delimiter == c {
                return (.endFieldDelim, .discard)
            } else if o.terminator.matches(c) {
                return (.endFieldTerm, .epsilon)
            } else {
                return (.inField, .copyToOutput)
            }
        case .inQuotedField:
            if o.quoting && o.quote == c {
                return (.inDoubleEscapedQuote, .discard)
            } else if o.quoting && o.escape == c {
                return (.inEscapedQuote, .discard)
            } else {
                return (.inQuotedField, .copyToOutput)
            }
        case .inEscapedQuote:
            return (.inQuotedField, .copyToOutput)
        case .inDoubleEscapedQuote:
            if o.quoting && o.doubleQuote && o.quote == c {
                return (.inQuotedField, .copyToOutput)
            } else if o.delimiter == c {
                return (.endFieldDelim, .discard)
            } else if o.terminator.matches(c) {
                return (.endFieldTerm, .epsilon)
            } else {
                return (.inField, .copyToOutput)
            }
        case .inComment:
            return c == 0x0A ? (.startRecord, .discard) : (.inComment, .discard)
        case .inRecordTerm:
            if o.terminator.isCRLF && c == 0x0D {
                return (.crlf, .discard)
            }
            return (.endRecord, .discard)
        case .crlf:
            return c == 0x0A ? (.startRecord, .discard) : (.startRecord, .epsilon)
        }
    }
}

// MARK: - NFA

enum NFAInputAction: Sendable {
    case epsilon
    case copyToOutput
    case discard
}

enum NFAState: UInt8, Sendable, CaseIterable {
    // Only reachable through epsilon transitions, so absent from the DFA.
    case endFieldTerm = 200
    case inRecordTerm = 201
    case end = 202

    // DFA states, ordered so that final states compare greatest.
    case startRecord = 0
    case startField = 1
    case inField = 2
    case inQuotedField = 3
    case inEscapedQuote = 4
    case inDoubleEscapedQuote = 5
    case inComment = 6
    case endFieldDelim = 7
    case endRecord = 8
    case crlf = 9

    static let dfaStates: [NFAState] = [
        .startRecord, .startField, .endFieldDelim, .inField, .inQuotedField,
        .inEscapedQuote, .inDoubleEscapedQuote, .inComment, .endRecord, .crlf,
    ]

    var isFieldFinal: Bool {
        switch self {
        case .end, .endRecord, .crlf, .endFieldDelim: return true
        default: return false
        }
    }
}

extension CSVParser.ReadFieldResult {
    fileprivate init(nfa state: NFAState) {
        switch state {
        case .end: self = .end
        case .endRecord, .crlf: self = .field(recordEnd: true)
        case .endFieldDelim: self = .field(recordEnd: false)
        default: self = .inputEmpty
        }
    }
}

extension CSVParser.ReadRecordResult {
    fileprivate init(nfa state: NFAState) {
        switch state {
        case .end: self = .end
        case .endRecord, .crlf: self = .record
        default: self = .inputEmpty
        }
    }
}

// MARK: - DFA

/// The table-driven form of the NFA. Bytes are first mapped to one of at most
/// seven equivalence classes; a state is the offset of its row in the table.
private struct DFA: Sendable {
    var trans: [UInt8]
    var hasOutput: [Bool]
    var classes: [UInt8]
    let classCount: Int
    var inField = 0
    var inQuoted = 0
    var finalField = 0
    var finalRecord = 0

    init(options o: CSVParser.Options) {
        var classes = [UInt8](repeating: 0, count: 256)
        var next = 1
        func add(_ b: UInt8) {
            classes[Int(b)] = UInt8(next)
            next += 1
        }
        add(o.delimiter)
        if o.quoting {
            add(o.quote)
            if let e = o.escape { add(e) }
        }
        if let c = o.comment { add(c) }
        switch o.terminator {
        case .byte(let b): add(b)
        case .crlf:
            add(0x0D)
            add(0x0A)
        }
        self.classes = classes
        self.classCount = next
        // Ten DFA states; state numbers up to 9 times at most 7 classes.
        let size = 10 * next
        self.trans = [UInt8](repeating: 0, count: size)
        self.hasOutput = [Bool](repeating: false, count: size)

        for nfa in NFAState.dfaStates {
            for c in 0...255 {
                let byte = UInt8(c)
                var result: (NFAState, NFAInputAction) = (nfa, .epsilon)
                repeat {
                    result = CSVParser.transitionNFA(o, result.0, byte)
                } while result.0 != .end && result.1 == .epsilon
                let idx = state(nfa) + Int(classes[c])
                trans[idx] = UInt8(state(result.0))
                hasOutput[idx] = result.1 == .copyToOutput
            }
        }
        inField = state(.inField)
        inQuoted = state(.inQuotedField)
        finalField = state(.endFieldDelim)
        finalRecord = state(.endRecord)
    }

    func state(_ nfa: NFAState) -> Int {
        Int(nfa.rawValue) * classCount
    }

    func fieldResult(_ state: Int, isFinalTransition: Bool) -> CSVParser.ReadFieldResult {
        if state >= finalRecord {
            return .field(recordEnd: true)
        } else if state == finalField {
            return .field(recordEnd: false)
        } else if isFinalTransition && state == 0 {
            return .end
        }
        return .inputEmpty
    }

    func recordResult(_ state: Int, isFinalTransition: Bool) -> CSVParser.ReadRecordResult {
        if state >= finalRecord {
            return .record
        } else if isFinalTransition && state == 0 {
            return .end
        }
        return .inputEmpty
    }
}
