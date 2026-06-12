# peg.zig

一个基于 comptime 的 PEG（解析表达式文法）解析器组合子库，使用 Zig 编写。

所有解析器在编译期求值，实现零成本抽象，无运行时分发开销。

## 快速开始

```bash
zig build test
```

## 用法

```zig
const peg = @import("peg.zig");

// 基础解析器
const res = try peg.tag("hello")("hello world");
// res.matched == "hello", res.rest == " world"

const c = try peg.char('a')("abc");
// c.matched == "a", c.rest == "bc"

// 使用组合子组合解析器
const p = comptime peg.seq(.{ peg.alpha, peg.many(peg.alnum) });
const r = try p("foo123 = 42");
// r.matched == "foo123", r.rest == " = 42"
```

## API 参考

### 核心类型

| 类型 | 说明 |
|------|------|
| `Result` | `{ .matched: []const u8, .rest: []const u8 }` — 匹配结果与剩余输入 |
| `ResultT(T)` | `{ .matched: []const u8, .value: T, .rest: []const u8 }` — 带类型转换的匹配结果 |
| `Parser` | `*const fn ([]const u8) Error!Result` — 解析器函数签名 |
| `Error` | `error{ ParseError, OutOfMemory }` — 解析错误类型 |

### 基础解析器

| 函数 | 签名 | 说明 |
|------|------|------|
| `tag` | `comptime str: []const u8` | 精确匹配字符串字面量 |
| `char` | `comptime c: u8` | 匹配单个字符 |
| `satisfy` | `comptime pred: *const fn (u8) bool` | 匹配满足谓词的字符 |
| `any` | 运行时 | 匹配任意单个字符 |
| `eof` | 运行时 | 匹配输入末尾 |

### 组合子

| 函数 | 签名 | 说明 |
|------|------|------|
| `seq` | `comptime parsers: anytype` | 顺序组合 — 依次匹配所有解析器 |
| `choice` | `comptime parsers: anytype` | 有序选择 — 首个匹配即返回 |
| `many` | `comptime parser: anytype` | 零次或多次匹配（含无限循环保护） |
| `many1` | `comptime parser: anytype` | 一次或多次匹配（含无限循环保护） |
| `opt` | `comptime parser: anytype` | 可选匹配（零次或一次） |
| `andp` | `comptime parser: anytype` | 正向前瞻 — 断言匹配但不消耗输入 |
| `notp` | `comptime parser: anytype` | 负向前瞻 — 断言不匹配，不消耗输入 |
| `map` | `comptime parser, T, f` | 将匹配文本转换为类型化值 |
| `between` | `comptime open, parser, close` | 用开闭定界符包裹解析器 |
| `sepBy1` | `comptime parser, sep` | 一个或多个由分隔符分隔的元素（含无限循环保护） |
| `manyN` | `comptime parser, n` | 精确匹配 n 次 |
| `mapTry` | `comptime parser, T, f` | 将匹配文本转换为类型化值（映射函数可返回错误） |

### 预定义解析器

| 名称 | 说明 |
|------|------|
| `digit` | 匹配 `'0'`-`'9'` |
| `alpha` | 匹配 `'a'`-`'z'` 或 `'A'`-`'Z'` |
| `alnum` | 匹配字母或数字 |
| `space` | 匹配空格、制表符、换行符、回车符、垂直制表符、换页符 |
| `spaces` | 匹配零个或多个空白字符 |
| `lower` | 匹配 `'a'`-`'z'` |
| `upper` | 匹配 `'A'`-`'Z'` |
| `hexDigit` | 匹配 `'0'`-`'9'`、`'a'`-`'f'` 或 `'A'`-`'F'` |

### 字符谓词

| 函数 | 说明 |
|------|------|
| `isDigit` | `c >= '0' and c <= '9'` |
| `isAlpha` | 小写或大写字母 |
| `isAlnum` | 字母或数字 |
| `isSpace` | 空格、制表符、换行符、回车符、垂直制表符（`\x0b`）、换页符（`\x0c`） |
| `isLower` | 小写字母 |
| `isUpper` | 大写字母 |
| `isHexDigit` | 十进制数字或 `a`-`f`/`A`-`F` |

## 示例

### 整数字面量

```zig
const p = comptime peg.seq(.{ peg.opt(peg.char('-')), peg.many1(peg.digit) });
const r1 = try p("123");    // r1.matched == "123"
const r2 = try p("-456");   // r2.matched == "-456"
```

### 引号字符串

```zig
const p = comptime peg.between(
    peg.char('"'),
    peg.many(peg.satisfy(struct {
        pub fn p(c: u8) bool { return c != '"'; }
    }.p)),
    peg.char('"'),
);
const r = try p("\"hello\" world"); // r.matched == "\"hello\""
```

### 逗号分隔的数字

```zig
const p = comptime peg.sepBy1(peg.many1(peg.digit), peg.char(','));
const r = try p("1,23,456"); // r.matched == "1,23,456"
```

### 值类型转换

```zig
const parseIntSafe = struct {
    pub fn f(s: []const u8) peg.Error!i64 {
        return std.fmt.parseInt(i64, s, 10) catch peg.Error.ParseError;
    }
}.f;
const p = peg.map(peg.many1(peg.digit), peg.Error!i64, parseIntSafe);
const r = try p("123abc"); // try r.value == 123, r.matched == "123"
```

### 十六进制颜色码

```zig
const p = comptime peg.seq(.{
    peg.char('#'),
    peg.hexDigit, peg.hexDigit, peg.hexDigit,
    peg.hexDigit, peg.hexDigit, peg.hexDigit,
});
const r = try p("#a1B2c3 rest"); // r.matched == "#a1B2c3"
```

### 标识符

```zig
const p = seq(.{ peg.alpha, peg.many(peg.alnum) });
const r = try p("foo123 = 42"); // r.matched == "foo123", r.rest == " = 42"
```

### 括号表达式

```zig
const p = comptime peg.between(
    peg.char('('),
    peg.many1(peg.choice(.{ peg.digit, peg.alpha, peg.space })),
    peg.char(')'),
);
const r = try p("(a b c) rest"); // r.matched == "(a b c)"
```

### 邮箱格式

```zig
const local_char = comptime peg.choice(.{ peg.alnum, peg.char('.'), peg.char('_'), peg.char('-') });
const domain_char = comptime peg.choice(.{ peg.alnum, peg.char('.') });
const p = comptime peg.seq(.{ peg.many1(local_char), peg.char('@'), peg.many1(domain_char) });
const r = try p("user.name@example.com rest"); // r.matched == "user.name@example.com"
```

## 设计决策

- **编译期优先**：所有组合子要求编译期已知的解析器，实现完全内联和零成本抽象。
- **无限循环保护**：`many`/`many1`/`sepBy1` 检测解析器成功但未消耗输入的情况并自动退出循环。
- **错误传播**：`OutOfMemory` 始终向上传播；仅 `ParseError` 被 choice/optional 等组合子捕获。
- **类型安全组合**：`choice`/`opt` 构造新的 `Result` 值，确保与 `map` 产生的 `ResultT(T)` 解析器兼容。
- **零分配**：纯解析，无堆分配 — 所有结果均为原始输入的切片。

## CLI 工具

项目包含一个命令行解析工具 `peg`：

```bash
# 构建 CLI
zig build

# 解析算术表达式
./zig-out/bin/peg expr "1 + 2 * 3"
# 输出: 1 + 2 * 3
#       = 7

# 解析标识符
./zig-out/bin/peg ident "foo123"
# 输出: matched: foo123
#       rest:

# 解析整数
./zig-out/bin/peg int "-456"

# 解析邮箱格式
./zig-out/bin/peg email "user@example.com"

# 解析十六进制颜色
./zig-out/bin/peg hex "#a1B2c3"

# 从文件解析
./zig-out/bin/peg file input.txt expr
```

支持的命令：`expr`、`ident`、`int`、`email`、`hex`、`phone`、`idcard`、`url`、`ipv4`、`date`、`zip`、`json-fmt`、`json-min`、`json-csv`、`json-validate`、`sql-fmt`、`uuid`、`cron`、`url-parse`、`text-stat`、`dsl <query> <json-data>`、`file`、`help`。

### JSON 工具

```bash
# JSON 美化
./zig-out/bin/peg json-fmt '{"name":"Alice","age":30}'

# JSON 压缩
./zig-out/bin/peg json-min '{"name":"Alice","age":30}'

# JSON 转 CSV（数组对象）
./zig-out/bin/peg json-csv '[{"name":"Alice","age":30},{"name":"Bob","age":25}]'
# 输出:
# "name","age"
# "Alice",30
# "Bob",25

# JSON 表单字段验证（支持 phone/email/idcard/url/ipv4/date/zip）
# 输出每个字段的 pass 和 errmsg
./zig-out/bin/peg json-validate '{"phone":"13800138000","email":"alice@example.com","zip":"10000"}'
# 输出: {"phone":{"pass":true,"errmsg":""},"email":{"pass":true,"errmsg":""},"zip":{"pass":false,"errmsg":"Invalid zip format"}}
```

### SQL 格式化

```bash
./zig-out/bin/peg sql-fmt "SELECT id,name FROM users WHERE age > 18;"
# 输出:
# SELECT id,name
# FROM users
# WHERE age > 18;
```

### oschina 工具支持

```bash
# UUID 验证
./zig-out/bin/peg uuid "550e8400-e29b-41d4-a716-446655440000"

# Crontab 表达式验证
./zig-out/bin/peg cron "0 2 * * *"

# URL 解析
./zig-out/bin/peg url-parse "https://example.com:8080/path?query=1#frag"

# 文本统计
./zig-out/bin/peg text-stat "Hello world\nLine two"
```

### 数据分析 DSL

```bash
# 对 JSON 数组执行类 SQL 查询（SELECT / WHERE）
./zig-out/bin/peg dsl "SELECT name WHERE age > 25" '[{"name":"Alice","age":30},{"name":"Bob","age":20}]'
# 输出: [{"name":"Alice"}]
```

## 构建依赖

| 组件 | 依赖 | 安装方式 |
|------|------|----------|
| CLI / 库 / 测试 | 无 | `zig build` |
| NNG 服务端 | libnng | macOS: `brew install nng`，Ubuntu: `apt install libnng-dev` |
| HTTP 服务 | libevent | macOS: `brew install libevent`，Ubuntu: `apt install libevent-dev` |
| WASM 模块 | 无 | `zig build`（自动生成 `zig-out/bin/peg-wasm.wasm`） |

## NNG 服务端

项目包含一个基于 NNG (req/rep 模式) 的 PEG 解析服务端：

```bash
# 构建服务端（需要安装 nng 库）
zig build

# 启动服务端
./zig-out/bin/peg-server
# PEG Server listening on tcp://localhost:5555
```

通信协议：
```
<GRAMMAR> <input> -> OK <result> | ERR <reason>
```

支持的文法：`EXPR`、`IDENT`、`INT`、`EMAIL`、`HEX`、`PHONE`、`IDCARD`、`URL`、`IPV4`、`DATE`、`ZIP`、`JSON-FMT`、`JSON-MIN`、`JSON-CSV`、`JSON-VALIDATE`、`SQL-FMT`。

示例（使用 nng 客户端或 nc）：
```bash
# 发送请求
printf 'EXPR 1 + 2 * 3' | nngcat --req --connect tcp://localhost:5555
# 接收响应
# OK 7
```

## WASM 模块

项目支持编译为 WebAssembly 模块，供浏览器或 JS 宿主调用：

```bash
# 编译 WASM 模块
zig build
# 输出: zig-out/bin/peg-wasm.wasm
```

导出的函数（C ABI）：

| 函数 | 说明 |
|------|------|
| `wasmAlloc(size)` | 分配内存，返回指针 |
| `wasmFree(ptr, size)` | 释放内存 |
| `wasmReset()` | 重置内部分配器 |
| `pegTag(input, tag)` | 运行时标签匹配 |
| `jsonPrettify(input)` | JSON 美化 |
| `jsonMinify(input)` | JSON 压缩 |
| `jsonToCsv(input)` | JSON 转 CSV |
| `sqlFormat(input)` | SQL 格式化 |
| `validateUuid(input)` | UUID 验证 |
| `validateCrontab(input)` | Crontab 验证 |
| `validateUrl(input)` | URL 验证 |
| `dslQuery(query, data)` | DSL 查询 |

JS 调用示例：
```js
const wasm = await WebAssembly.instantiateStreaming(fetch('peg-wasm.wasm'));
const exports = wasm.instance.exports;

// 分配输入内存
const input = new TextEncoder().encode('{"name":"Alice"}');
const ptr = exports.wasmAlloc(input.length);
new Uint8Array(exports.memory.buffer, ptr, input.length).set(input);

// 分配输出长度指针（WASM32 上 usize 为 4 字节）
const outLenPtr = exports.wasmAlloc(4);

// 调用函数
const outPtr = exports.jsonPrettify(ptr, input.length, outLenPtr);
const outLen = new Uint32Array(exports.memory.buffer, outLenPtr, 1)[0];
const result = new Uint8Array(exports.memory.buffer, outPtr, outLen);
console.log(new TextDecoder().decode(result));

// 请求间重置内存（重要：FBA 不会自动释放）
exports.wasmReset();
```

## HTTP API 服务

项目包含一个基于 libevent 的高性能 HTTP REST API 服务：

```bash
# 构建 HTTP 服务（需要安装 libevent）
zig build

# 启动服务（默认端口 8080，绑定 0.0.0.0）
./zig-out/bin/peg-http
# 指定端口
./zig-out/bin/peg-http -p 3000
# 指定绑定地址
./zig-out/bin/peg-http -p 3000 -b 127.0.0.1
```

### 特性

- **CORS 跨域支持**：所有端点自动添加 `Access-Control-Allow-Origin: *`
- **请求日志**：记录方法、URI、状态码、耗时（秒）
- **安全限制**：最大请求体 10MB、最大请求头 64KB、30 秒超时
- **优雅关闭**：捕获 SIGINT/SIGTERM 信号，完成当前请求后退出
- **运行指标**：`/metrics` 端点提供请求数、错误数、运行时长

### API 端点

| 端点 | 方法 | 请求体 | 响应 |
|------|------|--------|------|
| `/health` | GET | - | `{"status":"ok"}` |
| `/metrics` | GET | - | `{"requests":N,"errors":N,"uptime_sec":N}` |
| `/api/json/prettify` | POST | JSON 字符串 | 美化后的 JSON |
| `/api/json/minify` | POST | JSON 字符串 | 压缩后的 JSON |
| `/api/json/to-csv` | POST | JSON 数组 | CSV |
| `/api/sql/format` | POST | SQL 字符串 | 格式化 SQL |
| `/api/validate/uuid` | POST | UUID 字符串 | `{"valid":true/false}` |
| `/api/validate/crontab` | POST | Crontab 字符串 | `{"valid":true/false}` |
| `/api/validate/url` | POST | URL 字符串 | `{"valid":true/false}` |
| `/api/dsl/query` | POST | `{"query":"...","data":"..."}` | 查询结果 JSON |
| `/api/peg/parse` | POST | `{"input":"...","grammar":"..."}` | `{"matched":true/false}` |

### 调用示例

```bash
# 健康检查
curl http://localhost:8080/health

# 运行指标
curl http://localhost:8080/metrics

# JSON 美化
curl -X POST http://localhost:8080/api/json/prettify \
  -H "Content-Type: application/json" \
  -d '{"name":"Alice","age":30}'

# DSL 查询
curl -X POST http://localhost:8080/api/dsl/query \
  -H "Content-Type: application/json" \
  -d '{"query":"SELECT name WHERE age > 25","data":"[{\"name\":\"Alice\",\"age\":30}]"}'
```

## Zig 版本

需要 Zig 0.16.0+。
