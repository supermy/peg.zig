const std = @import("std");

pub const Error = error{
    ParseError,
    OutOfMemory,
};

pub const Result = struct {
    matched: []const u8,
    rest: []const u8,
};

pub fn ResultT(comptime T: type) type {
    return struct {
        matched: []const u8,
        value: T,
        rest: []const u8,
    };
}

pub const Parser = *const fn ([]const u8) Error!Result;

pub fn tag(comptime str: []const u8) Parser {
    if (str.len == 0) @compileError("tag() does not accept empty strings");
    return struct {
        pub fn parse(input: []const u8) Error!Result {
            if (input.len < str.len) return Error.ParseError;
            if (!std.mem.eql(u8, input[0..str.len], str)) return Error.ParseError;
            return Result{ .matched = input[0..str.len], .rest = input[str.len..] };
        }
    }.parse;
}

pub fn char(comptime c: u8) Parser {
    return struct {
        pub fn parse(input: []const u8) Error!Result {
            if (input.len == 0 or input[0] != c) return Error.ParseError;
            return Result{ .matched = input[0..1], .rest = input[1..] };
        }
    }.parse;
}

pub fn satisfy(comptime pred: *const fn (u8) bool) Parser {
    return struct {
        pub fn parse(input: []const u8) Error!Result {
            if (input.len == 0 or !pred(input[0])) return Error.ParseError;
            return Result{ .matched = input[0..1], .rest = input[1..] };
        }
    }.parse;
}

pub fn any(input: []const u8) Error!Result {
    if (input.len == 0) return Error.ParseError;
    return Result{ .matched = input[0..1], .rest = input[1..] };
}

pub fn eof(input: []const u8) Error!Result {
    if (input.len != 0) return Error.ParseError;
    return Result{ .matched = "", .rest = input };
}

pub fn seq(comptime parsers: anytype) Parser {
    return struct {
        pub fn parse(input: []const u8) Error!Result {
            var rest = input;
            var total_len: usize = 0;
            inline for (parsers) |p| {
                const res = try p(rest);
                total_len += res.matched.len;
                rest = res.rest;
            }
            return Result{ .matched = input[0..total_len], .rest = rest };
        }
    }.parse;
}

pub fn choice(comptime parsers: anytype) Parser {
    return struct {
        pub fn parse(input: []const u8) Error!Result {
            inline for (parsers) |p| {
                if (p(input)) |res| {
                    return Result{ .matched = res.matched, .rest = res.rest };
                } else |e| switch (e) {
                    Error.ParseError => {},
                    Error.OutOfMemory => return e,
                }
            }
            return Error.ParseError;
        }
    }.parse;
}

pub fn many(comptime parser: anytype) Parser {
    return struct {
        pub fn parse(input: []const u8) Error!Result {
            var rest = input;
            var total_len: usize = 0;
            while (true) {
                if (parser(rest)) |res| {
                    const new_rest = res.rest;
                    if (new_rest.len == rest.len) break; // prevent infinite loop
                    total_len += res.matched.len;
                    rest = new_rest;
                } else |e| switch (e) {
                    Error.ParseError => break,
                    Error.OutOfMemory => return e,
                }
            }
            return Result{ .matched = input[0..total_len], .rest = rest };
        }
    }.parse;
}

pub fn many1(comptime parser: anytype) Parser {
    return struct {
        pub fn parse(input: []const u8) Error!Result {
            const first = try parser(input);
            var rest = first.rest;
            var total_len = first.matched.len;
            while (true) {
                if (parser(rest)) |res| {
                    const new_rest = res.rest;
                    if (new_rest.len == rest.len) break; // prevent infinite loop
                    total_len += res.matched.len;
                    rest = new_rest;
                } else |e| switch (e) {
                    Error.ParseError => break,
                    Error.OutOfMemory => return e,
                }
            }
            return Result{ .matched = input[0..total_len], .rest = rest };
        }
    }.parse;
}

/// manyN(parser, n) matches exactly n occurrences of parser.
pub fn manyN(comptime parser: anytype, comptime n: usize) Parser {
    return struct {
        pub fn parse(input: []const u8) Error!Result {
            var rest = input;
            var total_len: usize = 0;
            var i: usize = 0;
            while (i < n) : (i += 1) {
                const res = try parser(rest);
                total_len += res.matched.len;
                rest = res.rest;
            }
            return Result{ .matched = input[0..total_len], .rest = rest };
        }
    }.parse;
}

pub fn opt(comptime parser: anytype) Parser {
    return struct {
        pub fn parse(input: []const u8) Error!Result {
            if (parser(input)) |res| {
                return Result{ .matched = res.matched, .rest = res.rest };
            } else |e| switch (e) {
                Error.ParseError => return Result{ .matched = "", .rest = input },
                Error.OutOfMemory => return e,
            }
        }
    }.parse;
}

pub fn andp(comptime parser: anytype) Parser {
    return struct {
        pub fn parse(input: []const u8) Error!Result {
            _ = try parser(input);
            return Result{ .matched = "", .rest = input };
        }
    }.parse;
}

pub fn notp(comptime parser: anytype) Parser {
    return struct {
        pub fn parse(input: []const u8) Error!Result {
            if (parser(input)) |_| return Error.ParseError else |e| switch (e) {
                Error.ParseError => {},
                Error.OutOfMemory => return e,
            }
            return Result{ .matched = "", .rest = input };
        }
    }.parse;
}

pub fn map(
    comptime parser: anytype,
    comptime T: type,
    comptime f: *const fn ([]const u8) T,
) *const fn ([]const u8) Error!ResultT(T) {
    return struct {
        pub fn parse(input: []const u8) Error!ResultT(T) {
            const res = try parser(input);
            return ResultT(T){ .matched = res.matched, .value = f(res.matched), .rest = res.rest };
        }
    }.parse;
}

/// mapTry is like map but the transformation function can fail.
/// Errors from f are propagated automatically.
pub fn mapTry(
    comptime parser: anytype,
    comptime T: type,
    comptime f: *const fn ([]const u8) Error!T,
) *const fn ([]const u8) Error!ResultT(T) {
    return struct {
        pub fn parse(input: []const u8) Error!ResultT(T) {
            const res = try parser(input);
            const value = try f(res.matched);
            return ResultT(T){ .matched = res.matched, .value = value, .rest = res.rest };
        }
    }.parse;
}

/// between(open, parser, close) matches open, then parser, then close.
pub fn between(
    comptime open: anytype,
    comptime parser: anytype,
    comptime close: anytype,
) Parser {
    return seq(.{ open, parser, close });
}

/// sepBy(parser, sep) matches zero or more (parser, sep)* parser
pub fn sepBy(
    comptime parser: anytype,
    comptime sep: anytype,
) Parser {
    return struct {
        pub fn parse(input: []const u8) Error!Result {
            if (parser(input)) |first| {
                var rest = first.rest;
                var total_len = first.matched.len;
                while (true) {
                    const sep_res = sep(rest) catch |e| switch (e) {
                        Error.ParseError => break,
                        Error.OutOfMemory => return e,
                    };
                    const res = parser(sep_res.rest) catch |e| switch (e) {
                        Error.ParseError => break,
                        Error.OutOfMemory => return e,
                    };
                    if (res.rest.len == rest.len) break;
                    total_len += sep_res.matched.len + res.matched.len;
                    rest = res.rest;
                }
                return Result{ .matched = input[0..total_len], .rest = rest };
            } else |e| switch (e) {
                Error.ParseError => return Result{ .matched = "", .rest = input },
                Error.OutOfMemory => return e,
            }
        }
    }.parse;
}

/// sepBy1(parser, sep) matches parser, then (sep, parser)*
pub fn sepBy1(
    comptime parser: anytype,
    comptime sep: anytype,
) Parser {
    return struct {
        pub fn parse(input: []const u8) Error!Result {
            const first = try parser(input);
            var rest = first.rest;
            var total_len = first.matched.len;
            while (true) {
                const sep_res = sep(rest) catch |e| switch (e) {
                    Error.ParseError => break,
                    Error.OutOfMemory => return e,
                };
                const res = parser(sep_res.rest) catch |e| switch (e) {
                    Error.ParseError => break,
                    Error.OutOfMemory => return e,
                };
                if (res.rest.len == rest.len) break; // prevent infinite loop
                total_len += sep_res.matched.len + res.matched.len;
                rest = res.rest;
            }
            return Result{ .matched = input[0..total_len], .rest = rest };
        }
    }.parse;
}

pub fn isDigit(c: u8) bool { return c >= '0' and c <= '9'; }
pub fn isAlpha(c: u8) bool { return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z'); }
pub fn isAlnum(c: u8) bool { return isAlpha(c) or isDigit(c); }
pub fn isSpace(c: u8) bool { return c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == '\x0b' or c == '\x0c'; }
pub fn isLower(c: u8) bool { return c >= 'a' and c <= 'z'; }
pub fn isUpper(c: u8) bool { return c >= 'A' and c <= 'Z'; }
pub fn isHexDigit(c: u8) bool { return isDigit(c) or (c >= 'a' and c <= 'f') or (c >= 'A' and c <= 'F'); }

pub const digit = satisfy(isDigit);
pub const alpha = satisfy(isAlpha);
pub const alnum = satisfy(isAlnum);
pub const space = satisfy(isSpace);
pub const spaces = many(space);
pub const lower = satisfy(isLower);
pub const upper = satisfy(isUpper);
pub const hexDigit = satisfy(isHexDigit);

// ============================================================
// Basic primitive tests
// ============================================================

test "tag literal" {
    const res = try tag("hello")("hello world");
    try std.testing.expectEqualStrings("hello", res.matched);
    try std.testing.expectEqualStrings(" world", res.rest);
}

test "tag fails on mismatch" {
    try std.testing.expectError(Error.ParseError, tag("hello")("world"));
}

test "tag on empty input" {
    try std.testing.expectError(Error.ParseError, tag("hello")(""));
}

test "char" {
    const res = try char('a')("abc");
    try std.testing.expectEqualStrings("a", res.matched);
    try std.testing.expectEqualStrings("bc", res.rest);
}

test "char on empty input" {
    try std.testing.expectError(Error.ParseError, char('a')(""));
}

test "satisfy" {
    const res = try satisfy(isDigit)("123");
    try std.testing.expectEqualStrings("1", res.matched);
}

test "satisfy no match" {
    try std.testing.expectError(Error.ParseError, satisfy(isDigit)("abc"));
}

test "satisfy empty input" {
    try std.testing.expectError(Error.ParseError, satisfy(isDigit)(""));
}

test "any" {
    const res = try any("abc");
    try std.testing.expectEqualStrings("a", res.matched);
    try std.testing.expectEqualStrings("bc", res.rest);
}

test "any on empty input" {
    try std.testing.expectError(Error.ParseError, any(""));
}

test "eof" {
    const res = try eof("");
    try std.testing.expectEqualStrings("", res.matched);
}

test "eof on non-empty" {
    try std.testing.expectError(Error.ParseError, eof("a"));
}

// ============================================================
// Combinator tests
// ============================================================

test "sequence" {
    const p = seq(.{ tag("ab"), tag("cd") });
    const res = try p("abcd");
    try std.testing.expectEqualStrings("abcd", res.matched);
    try std.testing.expectEqualStrings("", res.rest);
}

test "sequence partial fail" {
    const p = seq(.{ tag("ab"), tag("cd") });
    try std.testing.expectError(Error.ParseError, p("abxd"));
}

test "sequence empty" {
    const p = seq(.{});
    const res = try p("abc");
    try std.testing.expectEqualStrings("", res.matched);
    try std.testing.expectEqualStrings("abc", res.rest);
}

test "sequence with lookahead" {
    const p = seq(.{ andp(tag("ab")), tag("abc") });
    const res = try p("abc");
    try std.testing.expectEqualStrings("abc", res.matched);
    try std.testing.expectEqualStrings("", res.rest);
}

test "ordered choice first match" {
    const p = choice(.{ tag("foo"), tag("bar") });
    const res = try p("foobar");
    try std.testing.expectEqualStrings("foo", res.matched);
    try std.testing.expectEqualStrings("bar", res.rest);
}

test "ordered choice second match" {
    const p = choice(.{ tag("foo"), tag("bar") });
    const res = try p("barbaz");
    try std.testing.expectEqualStrings("bar", res.matched);
}

test "ordered choice all fail" {
    const p = choice(.{ tag("foo"), tag("bar") });
    try std.testing.expectError(Error.ParseError, p("baz"));
}

test "many zero or more" {
    const p = many(tag("ab"));
    const res = try p("ababac");
    try std.testing.expectEqualStrings("abab", res.matched);
    try std.testing.expectEqualStrings("ac", res.rest);
}

test "many empty input" {
    const p = many(tag("ab"));
    const res = try p("xyz");
    try std.testing.expectEqualStrings("", res.matched);
    try std.testing.expectEqualStrings("xyz", res.rest);
}

test "many no progress breaks loop" {
    // andp succeeds but consumes nothing; many must break to avoid infinite loop
    const p = many(andp(tag("a")));
    const res = try p("abc");
    try std.testing.expectEqualStrings("", res.matched);
    try std.testing.expectEqualStrings("abc", res.rest);
}

test "many1 requires at least one" {
    const p = many1(tag("ab"));
    try std.testing.expectError(Error.ParseError, p("xyz"));
}

test "many1 success" {
    const p = many1(tag("ab"));
    const res = try p("abab");
    try std.testing.expectEqualStrings("abab", res.matched);
}

test "manyN exact count" {
    const p = comptime manyN(digit, 3);
    const res = try p("123abc");
    try std.testing.expectEqualStrings("123", res.matched);
    try std.testing.expectEqualStrings("abc", res.rest);
}

test "manyN fail on insufficient" {
    const p = comptime manyN(digit, 3);
    try std.testing.expectError(Error.ParseError, p("12a"));
}

test "manyN zero" {
    const p = comptime manyN(digit, 0);
    const res = try p("123");
    try std.testing.expectEqualStrings("", res.matched);
    try std.testing.expectEqualStrings("123", res.rest);
}

test "many1 no progress breaks loop" {
    const p = many1(andp(tag("a")));
    const res = try p("abc");
    try std.testing.expectEqualStrings("", res.matched);
    try std.testing.expectEqualStrings("abc", res.rest);
}

test "optional present" {
    const p = seq(.{ opt(tag("ab")), tag("cd") });
    const res = try p("abcd");
    try std.testing.expectEqualStrings("abcd", res.matched);
}

test "optional absent" {
    const p = seq(.{ opt(tag("ab")), tag("cd") });
    const res = try p("cd");
    try std.testing.expectEqualStrings("cd", res.matched);
}

test "positive lookahead" {
    const p = seq(.{ andp(tag("ab")), tag("abc") });
    const res = try p("abc");
    try std.testing.expectEqualStrings("abc", res.matched);
}

test "negative lookahead" {
    const p = seq(.{ notp(tag("ab")), tag("cd") });
    const res = try p("cd");
    try std.testing.expectEqualStrings("cd", res.matched);
    try std.testing.expectError(Error.ParseError, p("ab"));
}

// ============================================================
// Map and typed result tests
// ============================================================

test "map to integer" {
    const p = map(many1(digit), i64, struct {
        pub fn f(s: []const u8) i64 {
            return std.fmt.parseInt(i64, s, 10) catch unreachable;
        }
    }.f);
    const res = try p("123abc");
    try std.testing.expectEqual(@as(i64, 123), res.value);
    try std.testing.expectEqualStrings("123", res.matched);
    try std.testing.expectEqualStrings("abc", res.rest);
}

test "map preserves matched for seq compatibility" {
    const digit_parser = map(many1(digit), i64, struct {
        pub fn f(s: []const u8) i64 {
            return std.fmt.parseInt(i64, s, 10) catch unreachable;
        }
    }.f);
    const res = try digit_parser("42xyz");
    try std.testing.expectEqualStrings("42", res.matched);
    try std.testing.expectEqual(@as(i64, 42), res.value);
    try std.testing.expectEqualStrings("xyz", res.rest);
}

test "mapTry propagates transform error" {
    const parseIntOrFail = struct {
        pub fn f(s: []const u8) Error!i64 {
            return std.fmt.parseInt(i64, s, 10) catch return Error.ParseError;
        }
    }.f;
    const p = mapTry(many1(digit), i64, parseIntOrFail);
    const res = try p("123abc");
    try std.testing.expectEqual(@as(i64, 123), res.value);
    try std.testing.expectEqualStrings("123", res.matched);
}

test "choice with map parser" {
    const p = choice(.{
        map(many1(digit), i64, struct {
            pub fn f(s: []const u8) i64 {
                return std.fmt.parseInt(i64, s, 10) catch unreachable;
            }
        }.f),
        tag("abc"),
    });
    const res = try p("123xyz");
    try std.testing.expectEqualStrings("123", res.matched);
}

// ============================================================
// Predefined parser tests
// ============================================================

test "digit parser" {
    const res = try digit("123");
    try std.testing.expectEqualStrings("1", res.matched);
    try std.testing.expectEqualStrings("23", res.rest);
    try std.testing.expectError(Error.ParseError, digit("abc"));
}

test "alpha parser" {
    const res = try alpha("abc");
    try std.testing.expectEqualStrings("a", res.matched);
    try std.testing.expectError(Error.ParseError, alpha("123"));
}

test "alnum parser" {
    const res = try alnum("a1");
    try std.testing.expectEqualStrings("a", res.matched);
    try std.testing.expectEqualStrings("1", res.rest);
    try std.testing.expectError(Error.ParseError, alnum("!"));
}

test "space parser" {
    const res = try space(" xyz");
    try std.testing.expectEqualStrings(" ", res.matched);
    try std.testing.expectEqualStrings("xyz", res.rest);
    try std.testing.expectError(Error.ParseError, space("abc"));
}

test "spaces parser" {
    const res = try spaces("   xyz");
    try std.testing.expectEqualStrings("   ", res.matched);
    try std.testing.expectEqualStrings("xyz", res.rest);
}

test "spaces on no space" {
    const res = try spaces("abc");
    try std.testing.expectEqualStrings("", res.matched);
    try std.testing.expectEqualStrings("abc", res.rest);
}

test "lower parser" {
    const res = try lower("abc");
    try std.testing.expectEqualStrings("a", res.matched);
    try std.testing.expectError(Error.ParseError, lower("ABC"));
}

test "upper parser" {
    const res = try upper("ABC");
    try std.testing.expectEqualStrings("A", res.matched);
    try std.testing.expectError(Error.ParseError, upper("abc"));
}

test "hexDigit parser" {
    const res1 = try hexDigit("a1");
    try std.testing.expectEqualStrings("a", res1.matched);
    const res2 = try hexDigit("F1");
    try std.testing.expectEqualStrings("F", res2.matched);
    try std.testing.expectError(Error.ParseError, hexDigit("g1"));
    try std.testing.expectError(Error.ParseError, hexDigit("G1"));
}

test "isSpace covers vertical tab and form feed" {
    try std.testing.expect(isSpace('\x0b')); // vertical tab
    try std.testing.expect(isSpace('\x0c')); // form feed
}

// ============================================================
// Common usage scenario tests
// ============================================================

test "scenario: integer literal" {
    // integer = ['-'], digit, { digit };
    const p = comptime seq(.{ opt(char('-')), many1(digit) });

    const r1 = try p("123");
    try std.testing.expectEqualStrings("123", r1.matched);

    const r2 = try p("-456");
    try std.testing.expectEqualStrings("-456", r2.matched);

    try std.testing.expectError(Error.ParseError, p("abc"));
}

test "scenario: quoted string" {
    const p = comptime between(
        char('"'),
        many(satisfy(struct {
            pub fn p(c: u8) bool { return c != '"'; }
        }.p)),
        char('"'),
    );

    const res = try p("\"hello world\" rest");
    try std.testing.expectEqualStrings("\"hello world\"", res.matched);
    try std.testing.expectEqualStrings(" rest", res.rest);
}

test "scenario: identifier" {
    const p = seq(.{ alpha, many(alnum) });

    const res = try p("foo123 = 42");
    try std.testing.expectEqualStrings("foo123", res.matched);
    try std.testing.expectEqualStrings(" = 42", res.rest);

    try std.testing.expectError(Error.ParseError, p("123foo"));
}

test "scenario: comma-separated numbers" {
    const p = comptime sepBy1(many1(digit), char(','));

    const res = try p("1,23,456");
    try std.testing.expectEqualStrings("1,23,456", res.matched);
    try std.testing.expectEqualStrings("", res.rest);
}

test "sepBy1 no progress breaks loop" {
    // zero-width parser should not cause infinite loop
    const p = comptime sepBy1(andp(tag("a")), char(','));
    const res = try p("abc");
    try std.testing.expectEqualStrings("", res.matched);
    try std.testing.expectEqualStrings("abc", res.rest);
}

test "scenario: parenthesized expression" {
    const p = comptime between(
        char('('),
        many1(choice(.{ digit, alpha, space })),
        char(')'),
    );

    const res = try p("(a b c) rest");
    try std.testing.expectEqualStrings("(a b c)", res.matched);
    try std.testing.expectEqualStrings(" rest", res.rest);
}

test "scenario: skip leading spaces then tag" {
    const p = comptime seq(.{ spaces, tag("let") });

    const res = try p("   let x = 1");
    try std.testing.expectEqualStrings("   let", res.matched);
    try std.testing.expectEqualStrings(" x = 1", res.rest);
}

test "scenario: hex color code" {
    const p = comptime seq(.{ char('#'), hexDigit, hexDigit, hexDigit, hexDigit, hexDigit, hexDigit });

    const res = try p("#a1B2c3 rest");
    try std.testing.expectEqualStrings("#a1B2c3", res.matched);
    try std.testing.expectEqualStrings(" rest", res.rest);

    // non-hex letters like 'g'-'z' should be rejected
    try std.testing.expectError(Error.ParseError, p("#gHzzzz rest"));
    try std.testing.expectError(Error.ParseError, p("#abc"));
}

test "scenario: email-like local part" {
    const local_char = comptime choice(.{ alnum, char('.'), char('_'), char('-') });
    const domain_char = comptime choice(.{ alnum, char('.') });
    const p = comptime seq(.{ many1(local_char), char('@'), many1(domain_char) });

    const res = try p("user.name@example.com rest");
    try std.testing.expectEqualStrings("user.name@example.com", res.matched);
    try std.testing.expectEqualStrings(" rest", res.rest);
}

test "scenario: nested many" {
    const outer = comptime many(seq(.{ tag("ab"), char(',') }));
    const p = comptime seq(.{ outer, tag("ab") });

    const res = try p("ab,ab,ab");
    try std.testing.expectEqualStrings("ab,ab,ab", res.matched);
    try std.testing.expectEqualStrings("", res.rest);
}

// ============================================================
// between tests
// ============================================================

test "between success" {
    const p = comptime between(char('('), many1(digit), char(')'));
    const res = try p("(123) rest");
    try std.testing.expectEqualStrings("(123)", res.matched);
    try std.testing.expectEqualStrings(" rest", res.rest);
}

test "between open mismatch" {
    const p = comptime between(char('('), many1(digit), char(')'));
    try std.testing.expectError(Error.ParseError, p("[123)"));
}

test "between close mismatch" {
    const p = comptime between(char('('), many1(digit), char(')'));
    try std.testing.expectError(Error.ParseError, p("(123]"));
}

test "between empty input" {
    const p = comptime between(char('('), many1(digit), char(')'));
    try std.testing.expectError(Error.ParseError, p(""));
}

// ============================================================
// sepBy and sepBy1 tests
// ============================================================

test "sepBy zero elements" {
    const p = comptime sepBy(many1(digit), char(','));
    const res = try p("abc");
    try std.testing.expectEqualStrings("", res.matched);
    try std.testing.expectEqualStrings("abc", res.rest);
}

test "sepBy one element" {
    const p = comptime sepBy(many1(digit), char(','));
    const res = try p("123abc");
    try std.testing.expectEqualStrings("123", res.matched);
    try std.testing.expectEqualStrings("abc", res.rest);
}

test "sepBy multiple elements" {
    const p = comptime sepBy(many1(digit), char(','));
    const res = try p("1,23,456");
    try std.testing.expectEqualStrings("1,23,456", res.matched);
    try std.testing.expectEqualStrings("", res.rest);
}

test "sepBy1 empty input" {
    const p = comptime sepBy1(many1(digit), char(','));
    try std.testing.expectError(Error.ParseError, p(""));
}

// ============================================================
// OutOfMemory propagation tests
// ============================================================

test "choice propagates OutOfMemory" {
    const failing = struct {
        pub fn parse(_: []const u8) Error!Result {
            return Error.OutOfMemory;
        }
    }.parse;
    const p = choice(.{ failing, tag("ok") });
    try std.testing.expectError(Error.OutOfMemory, p("ok"));
}

test "many propagates OutOfMemory" {
    const failing = struct {
        var call_count: usize = 0;
        pub fn parse(_: []const u8) Error!Result {
            call_count += 1;
            if (call_count <= 1) return Result{ .matched = "x", .rest = "" };
            return Error.OutOfMemory;
        }
    }.parse;
    const p = many(failing);
    try std.testing.expectError(Error.OutOfMemory, p("x"));
}

test "opt propagates OutOfMemory" {
    const failing = struct {
        pub fn parse(_: []const u8) Error!Result {
            return Error.OutOfMemory;
        }
    }.parse;
    const p = opt(failing);
    try std.testing.expectError(Error.OutOfMemory, p("ok"));
}

test "notp propagates OutOfMemory" {
    const failing = struct {
        pub fn parse(_: []const u8) Error!Result {
            return Error.OutOfMemory;
        }
    }.parse;
    const p = notp(failing);
    try std.testing.expectError(Error.OutOfMemory, p("ok"));
}

test "sepBy1 propagates OutOfMemory from sep" {
    const failing = struct {
        pub fn parse(_: []const u8) Error!Result {
            return Error.OutOfMemory;
        }
    }.parse;
    const p = sepBy1(tag("a"), failing);
    // first element succeeds, then sep is called and returns OOM
    try std.testing.expectError(Error.OutOfMemory, p("a"));
}

// ============================================================
// Recursive / nested scenario tests
// ============================================================

test "scenario: nested parentheses" {
    // Nested parentheses: balanced '(' ... ')' with arbitrary depth
    // Using a simple pattern: between('(', many1(choice({ digit, space })), ')')
    const inner = comptime many1(choice(.{ digit, space }));
    const p = comptime between(char('('), inner, char(')'));

    const r1 = try p("(1 2 3)");
    try std.testing.expectEqualStrings("(1 2 3)", r1.matched);

    // "((1))" fails because inner expects digit|space, not '('
    try std.testing.expectError(Error.ParseError, p("((1))"));
}

test "scenario: nested parentheses with outer wrapper" {
    const p = comptime between(
        char('('),
        between(char('('), many1(digit), char(')')),
        char(')'),
    );
    const res = try p("((123)) rest");
    try std.testing.expectEqualStrings("((123))", res.matched);
    try std.testing.expectEqualStrings(" rest", res.rest);
}

// ============================================================
// Property tests (invariants)
// ============================================================

test "many never returns ParseError" {
    // Invariant: many(p) always succeeds (matches zero or more)
    const p = many(tag("ab"));
    const res1 = try p("");
    try std.testing.expectEqualStrings("", res1.matched);
    const res2 = try p("xyz");
    try std.testing.expectEqualStrings("", res2.matched);
    const res3 = try p("abab");
    try std.testing.expectEqualStrings("abab", res3.matched);
}

test "opt never returns ParseError" {
    // Invariant: opt(p) always succeeds
    const p = opt(tag("ab"));
    const res1 = try p("abc");
    try std.testing.expectEqualStrings("ab", res1.matched);
    const res2 = try p("xyz");
    try std.testing.expectEqualStrings("", res2.matched);
}

test "seq with single parser is equivalent to parser" {
    const p1 = tag("abc");
    const p2 = seq(.{tag("abc")});
    const r1 = try p1("abcdef");
    const r2 = try p2("abcdef");
    try std.testing.expectEqualStrings(r1.matched, r2.matched);
    try std.testing.expectEqualStrings(r1.rest, r2.rest);
}

test "eof only succeeds on empty input" {
    const res = try eof("");
    try std.testing.expectEqualStrings("", res.matched);
    try std.testing.expectEqualStrings("", res.rest);
    try std.testing.expectError(Error.ParseError, eof("x"));
}
