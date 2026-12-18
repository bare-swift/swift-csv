# Test-parity exceptions

Per [RFC-0002](https://github.com/bare-swift/bare-swift/blob/main/rfcs/0002-test-parity-policy.md), this file records how the tests differ from upstream.

## Source: `csv-core` 0.1.12 (BurntSushi/rust-csv)

All 63 `parses_to!` cases in `src/reader.rs` are ported. Each runs four ways, as upstream does: NFA and DFA, by field and by record. The NFA is kept as an internal, test-only path for this reason.

`src/writer.rs` tests are ported, except where noted below.

Not ported, because output buffers grow here (the API appends to an `inout [UInt8]`, so there is no `OutputFull` or `OutputEndsFull` result):
- `stream_output_chunks`, `writer_one_field_stream_quote_partial`, `quote_stream_no_quotes` and `quote_stream_quotes`. Each of these feeds a fixed 2- or 4-byte output buffer.
- `stream_record_last_end_output_full`. It passes an empty `ends` buffer.
- The empty-output-buffer step of `stream_empty_output`. The rest of that test is ported.

The `ReadFieldNoCopy`/`ReadRecordNoCopy` variants are not ported. They don't exist in csv-core 0.1.12 either.

## Source: `csv` 1.3.1 (BurntSushi/rust-csv)

The unit tests in `src/reader.rs`, `src/writer.rs`, `src/byte_record.rs` and `src/string_record.rs` are ported, except:
- **serde.** `serialize_*` and every deserializer test are left out. Serde has no Swift equivalent here, and this package does not map records to types.
- **`io::Read` / `io::Write`.** `full_buffer_should_not_flush_underlying` tests flushing to an `io::Write` sink. `CSVWriter` writes to memory, and `CSVReader` reads from memory, so there is no buffer capacity or IO error.
- **`iter_forward_and_reverse`.** This test checks a double-ended iterator. `ByteRecord` is a `RandomAccessCollection`, so iterating in reverse is covered by `iter` instead.
- **`tests/tests.rs`.** These integration tests run the crate's examples as binaries against `examples/data`.

Other differences:
- `read_record` takes a `&mut record` and fills it even when it returns an error. `readRecord()` throws instead and returns no record.
- `ByteRecord::get(i)` returning `None` is checked with `count` and `indices`.

## Added tests

- Every `parses_to!` case is fed again in 1-byte chunks (`oneByteChunks`).
- The `.nonNumeric` number grammar is checked against Rust's `f64`/`i128` parsing.
- Bytes that need quoting per terminator, UTF-8 boundary cases (overlong forms, surrogates, past U+10FFFF), and `\x0B`, which is not trimmed.
- Error message text, `isDone`, invalid UTF-8 in a data record, writer dialects, `finish()`, and a writer-to-reader round trip.
- The `Reader::position` and `Writer::write_field` doc examples.
