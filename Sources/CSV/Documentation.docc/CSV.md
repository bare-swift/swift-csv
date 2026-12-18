# ``CSV``

A fast, streaming CSV reader and writer, translated from the Rust `csv` and `csv-core` crates. It's Sendable and Foundation-free.

## Overview

```swift
import CSV

var reader = CSVReader("city,pop\nBoston,4628910\nConcord,42695\n")
try reader.headers()                    // ["city", "pop"]
while let record = try reader.readRecord() {
    print(record[0], record[1])
}

var writer = CSVWriter()
try writer.writeRecord(["name", "note"])
try writer.writeRecord(["Ada", "says \"hi\", twice"])
writer.string   // "name,note\nAda,\"says \"\"hi\"\", twice\"\n"
```

The parser never fails: like `csv-core`, it prefers *a* parse over *no* parse.
Errors come only from the checks on top of it: records of unequal length, and
fields that are not UTF-8 when read as strings.

``CSVReader`` and ``CSVWriter`` work on bytes in memory. For data that arrives
in pieces, such as from a socket, feed chunks to ``CSVParser`` and format with
``CSVFormatter``. Both keep only a few bytes of state between calls.

## Topics

### Reading

- ``CSVReader``
- ``CSVParser``
- ``CSVTrim``
- ``CSVPosition``

### Writing

- ``CSVWriter``
- ``CSVFormatter``
- ``CSVQuoteStyle``

### Records

- ``ByteRecord``
- ``StringRecord``

### Dialect

- ``CSVTerminator``

### Errors

- ``CSVError``
