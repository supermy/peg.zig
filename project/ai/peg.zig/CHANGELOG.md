# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [0.6.0] - 2026-06-09

### Added

- oschina 工具支持 (`src/oschina_tools.zig`)：
  - `uuid`：UUID 格式验证（PEG 解析 xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx）
  - `cron`：Crontab 表达式验证（5 字段格式）
  - `url-parse`：URL 组件解析（scheme/host/path/query/fragment）
  - `text-stat`：文本统计（字符数/单词数/行数）
- 数据分析挖掘 DSL (`src/dsl_tool.zig`)：
  - 类 SQL 语法 `SELECT field1,field2 WHERE field op value`
  - 支持整数、浮点数、字符串、布尔值的比较运算（=, !=, >, <, >=, <=）
  - 支持 `*` 全字段选择和条件过滤
- 程序开发常用命令 (`src/dev_tool.zig`)：
  - `review`：代码审查，扫描 TODO/FIXME/panic/catch unreachable/unsafe/HACK
  - `tdd`：一键运行 `zig build test`
  - `refactor`：重构建议，检查长行/std.debug.print/变量命名
- `json-validate` 输出格式改进：返回 JSON 对象，每个字段包含 `pass`（true/false）和 `errmsg`（错误信息）

### Changed

- CLI 命令扩展至 25 个
- Server 支持文法扩展至 21 种
- 测试总数达到 133 个（全部通过）

## [0.5.0] - 2026-06-09

### Added

- JSON 工具 (`src/json_tool.zig`)：美化 (`prettify`)、压缩 (`minify`)、转 CSV (`toCsv`)、字段验证 (`validate`)
- SQL 格式化工具 (`src/sql_tool.zig`)：基于关键字识别的简单 SQL 美化
- CLI 新命令：`json-fmt`、`json-min`、`json-csv`、`json-validate`、`sql-fmt`
- Server 新文法：`JSON-FMT`、`JSON-MIN`、`JSON-CSV`、`JSON-VALIDATE`、`SQL-FMT`
- JSON 表单验证支持：对 JSON 对象中的 `phone`、`email`、`idcard`、`url`、`ipv4`、`date`、`zip` 字段进行 PEG 验证
- `manyN` 组合子：精确匹配 N 次（用于身份证号、日期、邮编等固定长度解析）
- JSON 工具测试：11 个测试（覆盖美化、压缩、CSV 转换、7 种字段验证及错误场景）
- SQL 工具测试：2 个测试（SELECT 和 INSERT 格式化）

### Changed

- CLI 命令列表扩展至 17 个命令
- Server 支持文法扩展至 16 种

## [0.4.0] - 2026-06-09

### Added

- CLI 工具 `peg`：支持 `expr`、`ident`、`int`、`email`、`hex`、`file`、`help` 命令
- NNG 服务端 `peg-server`：基于 req/rep 模式，支持 `EXPR`、`IDENT`、`INT`、`EMAIL`、`HEX` 文法解析
- CLI 算术表达式求值器：支持 `+`、`-`、`*`、`/` 和括号优先级
- CLI 测试用例（`main.zig`）：`parseExpr`、`parseTerm`、`parseFactor`、`parseNumber` 等 9 个测试
- Server 测试用例（`server_main.zig`）：`handleRequest` 的 8 个测试（覆盖全部文法和错误场景）
- `build.zig` 支持 CLI 和 Server 的可执行文件构建与测试

### Fixed

- Zig 0.16 `std.process.Init` API 适配：`main` 函数参数改为 `std.process.Init`
- Zig 0.16 `std.process.Args` 类型变更：`[:0]const u8` 改为 `[*:0]const u8`
- `ResultT(i64)` 缺少 `matched` 字段：在 `parseFactor` 的括号分支中补充 `matched` 计算
- `runFile` 中 Zig 0.16 `std.fs` 移除问题：改用 C 标准库 `fopen`/`fread` 读取文件
- `handleRequest` 空输入处理：空请求现在正确返回 `ERR MissingGrammar`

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
