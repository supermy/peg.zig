# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [0.3.0] - 2026-06-09

### Added

- `isHexDigit` predicate: matches `0-9`, `a-f`, `A-F`
- `hexDigit` predefined parser using `isHexDigit`
- `hexDigit` unit test with negative cases (rejects `g`-`z`/`G`-`Z`)
- `isSpace` now covers vertical tab (`\x0b`) and form feed (`\x0c`), consistent with C/POSIX `isspace()`
- `sepBy1` no-progress regression test
- Hex color scenario test now rejects non-hex characters (`#gHzzzz`)

### Fixed

- **`sepBy1` infinite loop**: Added no-progress detection (`res.rest.len == rest.len`) to prevent infinite loops with zero-width parsers, consistent with `many`/`many1`
- **`choice`/`opt` type incompatibility with `map`**: Changed from `return res` to `return Result{ .matched = res.matched, .rest = res.rest }`, ensuring all combinators can accept `map`-produced `ResultT(T)` parsers
- **`map` test `catch unreachable`**: Replaced with safe error propagation pattern (`catch return Error.ParseError`) to avoid promoting UB in example code
- **Hex color test semantic error**: Replaced `satisfy(isLower)`/`satisfy(isUpper)` with `hexDigit` to correctly reject non-hex letters

## [0.2.0] - 2026-06-09

### Added

- `between(open, parser, close)` combinator for delimited parsing
- `sepBy1(parser, sep)` combinator for separated repetition
- `ResultT(T)` now includes `.matched` field for composability with `seq`
- Predefined parser unit tests: `digit`, `alpha`, `alnum`, `space`, `spaces`, `lower`, `upper`
- Boundary tests for primitives: empty input, no-match cases
- Combinator edge case tests: empty `seq`, `choice` all-fail, `many`/`many1` no-progress loop protection
- 11 real-world scenario tests: integer literal, quoted string, identifier, comma-separated numbers, parenthesized expression, whitespace skipping, hex color code, email-like pattern, nested many
- `build.zig` build script with `zig build test` support (Zig 0.16 API)

### Fixed

- **`many`/`many1` infinite loop**: Added no-progress detection (`new_rest.len == rest.len`) to prevent infinite loops when a parser succeeds without consuming input (e.g., `andp`)
- **`choice` swallowing `OutOfMemory`**: `OutOfMemory` is now propagated instead of being silently caught alongside `ParseError`
- **`notp` swallowing `OutOfMemory`**: Same fix as `choice` — `OutOfMemory` is propagated, only `ParseError` is treated as expected failure
- **`opt` swallowing `OutOfMemory`**: `OutOfMemory` is now propagated; only `ParseError` triggers the optional fallback
- **`many`/`many1` swallowing `OutOfMemory`**: Loop body now discriminates `ParseError` (break) from `OutOfMemory` (return)
- **`sepBy1` swallowing `OutOfMemory`**: Both `sep` and `parser` errors are now discriminated; `OutOfMemory` propagates
- **`sepBy1` pointer arithmetic**: Replaced `after_sep.ptr - input.ptr` with incremental `total_len +=` to avoid potential UB from non-co-sourced slices

## [0.1.0] - 2026-06-09

### Added

- Core primitive parsers: `tag`, `char`, `satisfy`, `any`, `eof`
- Combinators: `seq`, `choice`, `many`, `many1`, `opt`, `andp`, `notp`, `map`
- Predefined parsers: `digit`, `alpha`, `alnum`, `space`, `spaces`, `lower`, `upper`
- Character predicates: `isDigit`, `isAlpha`, `isAlnum`, `isSpace`, `isLower`, `isUpper`
- Result types: `Result`, `ResultT(T)`
- 21 initial unit tests
