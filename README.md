# swift-csv

A fast, streaming CSV reader and writer, translated from the Rust [`csv`](https://crates.io/crates/csv) and [`csv-core`](https://crates.io/crates/csv-core) crates. It's Sendable and Foundation-free.

Part of the [bare-swift](https://github.com/bare-swift) ecosystem.

## Install

```swift
.package(url: "https://github.com/bare-swift/swift-csv.git", from: "0.1.0")
```

```swift
.product(name: "CSV", package: "swift-csv")
```

## Usage

```swift
import CSV

// Reading. The first row is a header row by default.
var reader = CSVReader("city,pop\nBoston,4628910\nConcord,42695\n")
try reader.headers()                    // ["city", "pop"]
while let record = try reader.readRecord() {
    print(record[0], record[1], record.position!.line)
}

// Options: delimiter, quote, escape, comments, trimming, flexible lengths...
var tsv = CSVReader(data, options: .init(delimiter: UInt8(ascii: "\t"), hasHeaders: false, trim: .all))

// Writing. Fields are quoted only when needed.
var writer = CSVWriter()
try writer.writeRecord(["name", "note"])
try writer.writeRecord(["Ada", "says \"hi\", twice"])
writer.string   // name,note\nAda,"says ""hi"", twice"\n
```

For input that arrives in chunks, use the low-level `CSVParser` (the `csv-core` state machine), which consumes any prefix of a buffer and resumes where it stopped:

```swift
var parser = CSVParser()
var output: [UInt8] = [], ends: [Int] = []
let (result, consumed) = parser.readRecord(chunk, into: &output, ends: &ends)
// result is .inputEmpty (feed more, or an empty buffer at EOF), .record or .end
```

Parsing never fails. Errors (`CSVError`) are records of unequal length when not `flexible`, and invalid UTF-8 when reading `StringRecord`s; `ByteRecord`s accept any bytes. Serde-style deserialization into structs is not part of this package.

## License

Apache 2.0 with LLVM exception. See [LICENSE](./LICENSE) and [NOTICE](./NOTICE).
