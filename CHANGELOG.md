# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.1.0] - 2026-12-18

### Added
- `CSVParser` is the `csv-core` reader: a table-driven DFA that reads fields or records from input chunks of any size, with configurable delimiter, terminator (`\r`/`\n`/`\r\n` or any byte), quote, escape, doubled quotes, comments and UTF-8 BOM skipping. It counts lines and never fails.
- `CSVFormatter` is the `csv-core` writer, with the `always`, `necessary`, `nonNumeric` and `never` quote styles.
- `CSVReader` reads `ByteRecord`s and `StringRecord`s from bytes in memory, with header rows, trimming, flexible or checked record lengths, positions (byte, line, record) and seeking.
- `CSVWriter` writes records or single fields, checks record lengths unless flexible, and quotes comment bytes.
- `CSVError` is the single error enum. Its `description` matches the csv crate's messages.
- The tests port csv-core's reader and writer tests and the csv crate's reader, writer and record tests.
