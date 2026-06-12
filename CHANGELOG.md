# 变更日志

本文件记录项目的所有重要变更。

格式基于 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)。

## [0.9.0] - 2026-06-09

### 新增

- **HTTP 服务优化** (`src/http_server.zig`)
  - CORS 跨域支持：所有端点自动添加 `Access-Control-Allow-*` 响应头
  - 请求日志：记录方法、URI、状态码、耗时（秒级）
  - 运行指标端点 `/metrics`：返回请求总数、错误数、运行时长
  - 安全限制：最大请求体 10MB、最大请求头 64KB、30 秒超时
  - 优雅关闭：捕获 SIGINT/SIGTERM，完成当前请求后退出
  - 支持绑定地址参数 `-b`（默认 `0.0.0.0`）

### 修复

- Zig 0.16 兼容性：`std.time.milliTimestamp` 不存在，改用 C `time()`

## [0.8.0] - 2026-06-09

### 新增

- **WASM 模块** (`src/wasm.zig`)：编译为 WebAssembly，支持浏览器/JS 宿主调用
  - 导出内存管理函数：`wasmAlloc`、`wasmFree`、`wasmReset`
  - 导出工具函数：`jsonPrettify`、`jsonMinify`、`jsonToCsv`、`sqlFormat`
  - 导出验证函数：`validateUuid`、`validateCrontab`、`validateUrl`
  - 导出 DSL 查询：`dslQuery`
  - 导出 PEG 匹配：`pegTag`（运行时标签匹配）
- **HTTP API 服务** (`src/http_server.zig`)：基于 libevent 的 REST API 服务
  - `/health` 健康检查
  - `/api/json/prettify`、`/api/json/minify`、`/api/json/to-csv`
  - `/api/sql/format`
  - `/api/validate/uuid`、`/api/validate/crontab`、`/api/validate/url`
  - `/api/dsl/query`
  - `/api/peg/parse`
- `build.zig` 新增 WASM 构建目标 (`wasm32-freestanding`) 和 HTTP 服务构建目标

### 变更

- **清除程序开发命令**：从 CLI 中移除 `review`、`tdd`、`refactor` 命令及相关代码
- 删除 `src/dev_tool.zig` 的 CLI 集成（模块保留）

## [0.7.0] - 2026-06-09

### 修复

- **除零未定义行为**：`parseTerm` 中 `@divTrunc` 前添加 `right.value == 0` 检查，除零现在返回 `ParseError` 而非 UB
- **`catch unreachable` 替换**：`skipSpaces` 和 `parseNumber` 中的 `catch unreachable` 替换为安全的错误处理
- **PEG 验证部分匹配**：`json-validate` 所有字段验证现在检查 `res.rest.len == 0`，确保完整消费输入（如 `"13800138000extra"` 不再通过 phone 验证）
- **JSON 字符串转义**：`stringifyPretty`/`stringifyMinify` 中字符串值现在正确转义 `\`、`"`、`\n`、`\r`、`\t` 及控制字符
- **CSV 列顺序错位**：`toCsv` 以第一个对象的 key 列表为基准，后续行按名取值，确保列顺序一致
- **parseUrl 内存泄漏**：`parseUrl` 中级联 `dupe` 添加 `errdefer` 释放，防止后续分配失败时泄漏前面已分配的内存
- **ftell 负值**：`readFileC` 和 `runFile` 中 `c.ftell` 返回负值时正确返回错误，避免 `@intCast` 对负值的 UB

### 变更

- CHANGELOG.md 改为中文

## [0.6.0] - 2026-06-09

### 新增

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

### 变更

- CLI 命令扩展至 25 个
- Server 支持文法扩展至 21 种
- 测试总数达到 133 个（全部通过）

## [0.5.0] - 2026-06-09

### 新增

- JSON 工具 (`src/json_tool.zig`)：美化 (`prettify`)、压缩 (`minify`)、转 CSV (`toCsv`)、字段验证 (`validate`)
- SQL 格式化工具 (`src/sql_tool.zig`)：基于关键字识别的简单 SQL 美化
- CLI 新命令：`json-fmt`、`json-min`、`json-csv`、`json-validate`、`sql-fmt`
- Server 新文法：`JSON-FMT`、`JSON-MIN`、`JSON-CSV`、`JSON-VALIDATE`、`SQL-FMT`
- JSON 表单验证支持：对 JSON 对象中的 `phone`、`email`、`idcard`、`url`、`ipv4`、`date`、`zip` 字段进行 PEG 验证
- `manyN` 组合子：精确匹配 N 次（用于身份证号、日期、邮编等固定长度解析）
- JSON 工具测试：11 个测试（覆盖美化、压缩、CSV 转换、7 种字段验证及错误场景）
- SQL 工具测试：2 个测试（SELECT 和 INSERT 格式化）

### 变更

- CLI 命令列表扩展至 17 个命令
- Server 支持文法扩展至 16 种

## [0.4.0] - 2026-06-09

### 新增

- CLI 工具 `peg`：支持 `expr`、`ident`、`int`、`email`、`hex`、`file`、`help` 命令
- NNG 服务端 `peg-server`：基于 req/rep 模式，支持 `EXPR`、`IDENT`、`INT`、`EMAIL`、`HEX` 文法解析
- CLI 算术表达式求值器：支持 `+`、`-`、`*`、`/` 和括号优先级
- CLI 测试用例（`main.zig`）：`parseExpr`、`parseTerm`、`parseFactor`、`parseNumber` 等 9 个测试
- Server 测试用例（`server_main.zig`）：`handleRequest` 的 8 个测试（覆盖全部文法和错误场景）
- `build.zig` 支持 CLI 和 Server 的可执行文件构建与测试

### 修复

- Zig 0.16 `std.process.Init` API 适配：`main` 函数参数改为 `std.process.Init`
- Zig 0.16 `std.process.Args` 类型变更：`[:0]const u8` 改为 `[*:0]const u8`
- `ResultT(i64)` 缺少 `matched` 字段：在 `parseFactor` 的括号分支中补充 `matched` 计算
- `runFile` 中 Zig 0.16 `std.fs` 移除问题：改用 C 标准库 `fopen`/`fread` 读取文件
- `handleRequest` 空输入处理：空请求现在正确返回 `ERR MissingGrammar`

## [0.3.0] - 2026-06-09

### 新增

- `isHexDigit` 谓词：匹配 `0-9`、`a-f`、`A-F`
- `hexDigit` 预定义解析器，使用 `isHexDigit`
- `hexDigit` 单元测试，包含否定用例（拒绝 `g`-`z`/`G`-`Z`）
- `isSpace` 现在覆盖垂直制表符（`\x0b`）和换页符（`\x0c`），与 C/POSIX `isspace()` 一致
- `sepBy1` 无进度回归测试
- 十六进制颜色场景测试现在拒绝非十六进制字符（`#gHzzzz`）

### 修复

- **`sepBy1` 死循环**：添加无进度检测（`res.rest.len == rest.len`），防止零宽度解析器导致无限循环，与 `many`/`many1` 行为一致
- **`choice`/`opt` 与 `map` 类型不兼容**：将 `return res` 改为 `return Result{ .matched = res.matched, .rest = res.rest }`，确保所有组合子可以接受 `map` 产生的 `ResultT(T)` 解析器
- **`map` 测试中的 `catch unreachable`**：替换为安全的错误传播模式（`catch return Error.ParseError`），避免在示例代码中引入未定义行为
- **十六进制颜色测试语义错误**：将 `satisfy(isLower)`/`satisfy(isUpper)` 替换为 `hexDigit`，正确拒绝非十六进制字母

## [0.2.0] - 2026-06-09

### 新增

- `between(open, parser, close)` 组合子，用于定界解析
- `sepBy1(parser, sep)` 组合子，用于分隔重复
- `ResultT(T)` 现在包含 `.matched` 字段，可与 `seq` 组合
- 预定义解析器单元测试：`digit`、`alpha`、`alnum`、`space`、`spaces`、`lower`、`upper`
- 原语边界测试：空输入、不匹配用例
- 组合子边界测试：空 `seq`、`choice` 全部失败、`many`/`many1` 无进度循环保护
- 11 个实际场景测试：整数字面量、带引号字符串、标识符、逗号分隔数字、括号表达式、空白跳过、十六进制颜色码、类邮箱模式、嵌套 many
- `build.zig` 构建脚本，支持 `zig build test`（Zig 0.16 API）

### 修复

- **`many`/`many1` 死循环**：添加无进度检测（`new_rest.len == rest.len`），防止解析器成功但不消耗输入时（如 `andp`）导致无限循环
- **`choice` 吞没 `OutOfMemory`**：`OutOfMemory` 现在被正确传播，而非与 `ParseError` 一起被静默捕获
- **`notp` 吞没 `OutOfMemory`**：与 `choice` 相同的修复——`OutOfMemory` 被传播，仅 `ParseError` 被视为预期失败
- **`opt` 吞没 `OutOfMemory`**：`OutOfMemory` 现在被传播；仅 `ParseError` 触发可选回退
- **`many`/`many1` 吞没 `OutOfMemory`**：循环体现在区分 `ParseError`（跳出循环）和 `OutOfMemory`（返回错误）
- **`sepBy1` 吞没 `OutOfMemory`**：`sep` 和 `parser` 的错误现在都被区分；`OutOfMemory` 正确传播
- **`sepBy1` 指针运算**：将 `after_sep.ptr - input.ptr` 替换为增量 `total_len +=`，避免非同源切片的潜在未定义行为

## [0.1.0] - 2026-06-09

### 新增

- 核心原语解析器：`tag`、`char`、`satisfy`、`any`、`eof`
- 组合子：`seq`、`choice`、`many`、`many1`、`opt`、`andp`、`notp`、`map`
- 预定义解析器：`digit`、`alpha`、`alnum`、`space`、`spaces`、`lower`、`upper`
- 字符谓词：`isDigit`、`isAlpha`、`isAlnum`、`isSpace`、`isLower`、`isUpper`
- 结果类型：`Result`、`ResultT(T)`
- 21 个初始单元测试
