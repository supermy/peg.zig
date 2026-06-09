const std = @import("std");
const peg = @import("peg");
const json_tool = @import("json_tool.zig");
const sql_tool = @import("sql_tool.zig");

const c = @cImport({
    @cInclude("nng/nng.h");
    @cInclude("nng/protocol/reqrep0/rep.h");
});

fn skipSpaces(input: []const u8) []const u8 {
    const res = peg.many(peg.space)(input) catch return input;
    return res.rest;
}

fn parseNumber(input: []const u8) peg.Error!peg.ResultT(i64) {
    const p = peg.map(peg.many1(peg.digit), i64, struct {
        pub fn f(s: []const u8) i64 {
            return std.fmt.parseInt(i64, s, 10) catch 0;
        }
    }.f);
    const res = p(input) catch return peg.Error.ParseError;
    return res;
}

fn isPhoneSecond(ch: u8) bool { return ch >= '3' and ch <= '9'; }

fn isUrlChar(ch: u8) bool {
    return peg.isAlnum(ch) or ch == '.' or ch == '-' or ch == '_' or ch == '/' or ch == '?' or ch == '&' or ch == '=' or ch == '%' or ch == '+' or ch == '#' or ch == '@' or ch == ':';
}

fn parseFactor(input: []const u8) peg.Error!peg.ResultT(i64) {
    const rest1 = skipSpaces(input);
    if (peg.char('(')(rest1)) |lparen| {
        const rest2 = skipSpaces(lparen.rest);
        const expr = try parseExpr(rest2);
        const rest3 = skipSpaces(expr.rest);
        const rparen = try peg.char(')')(rest3);
        const matched_len = input.len - rparen.rest.len;
        return peg.ResultT(i64){ .matched = input[0..matched_len], .value = expr.value, .rest = rparen.rest };
    } else |_| {}
    if (parseNumber(rest1)) |res| return res else |_| {}
    return peg.Error.ParseError;
}

fn parseTerm(input: []const u8) peg.Error!peg.ResultT(i64) {
    var left = try parseFactor(input);
    while (true) {
        const rest1 = skipSpaces(left.rest);
        if (peg.char('*')(rest1)) |op| {
            const rest2 = skipSpaces(op.rest);
            const right = try parseFactor(rest2);
            left.value = left.value * right.value;
            left.rest = right.rest;
        } else |_| {
            if (peg.char('/')(rest1)) |op| {
                const rest2 = skipSpaces(op.rest);
                const right = try parseFactor(rest2);
                if (right.value == 0) return peg.Error.ParseError;
                left.value = @divTrunc(left.value, right.value);
                left.rest = right.rest;
            } else |_| break;
        }
    }
    return left;
}

fn parseExpr(input: []const u8) peg.Error!peg.ResultT(i64) {
    var left = try parseTerm(input);
    while (true) {
        const rest1 = skipSpaces(left.rest);
        if (peg.char('+')(rest1)) |op| {
            const rest2 = skipSpaces(op.rest);
            const right = try parseTerm(rest2);
            left.value = left.value + right.value;
            left.rest = right.rest;
        } else |_| {
            if (peg.char('-')(rest1)) |op| {
                const rest2 = skipSpaces(op.rest);
                const right = try parseTerm(rest2);
                left.value = left.value - right.value;
                left.rest = right.rest;
            } else |_| break;
        }
    }
    return left;
}

fn handleRequest(input: []const u8, response_buf: []u8) []const u8 {
    var it = std.mem.splitScalar(u8, input, ' ');
    const grammar = it.next() orelse return "ERR MissingGrammar";
    if (grammar.len == 0) return "ERR MissingGrammar";
    const rest = it.rest();

    if (std.mem.eql(u8, grammar, "EXPR")) {
        const result = parseExpr(rest) catch return "ERR ParseError";
        return std.fmt.bufPrint(response_buf, "OK {d}", .{result.value}) catch return "ERR Format";
    } else if (std.mem.eql(u8, grammar, "IDENT")) {
        const p = peg.seq(.{ peg.alpha, peg.many(peg.alnum) });
        const res = p(rest) catch return "ERR ParseError";
        return std.fmt.bufPrint(response_buf, "OK {s}", .{res.matched}) catch return "ERR Format";
    } else if (std.mem.eql(u8, grammar, "INT")) {
        const p = peg.seq(.{ peg.opt(peg.char('-')), peg.many1(peg.digit) });
        const res = p(rest) catch return "ERR ParseError";
        return std.fmt.bufPrint(response_buf, "OK {s}", .{res.matched}) catch return "ERR Format";
    } else if (std.mem.eql(u8, grammar, "EMAIL")) {
        const local_char = comptime peg.choice(.{ peg.alnum, peg.char('.'), peg.char('_'), peg.char('-'), peg.char('+') });
        const domain_char = comptime peg.choice(.{ peg.alnum, peg.char('.') });
        const p = comptime peg.seq(.{ peg.many1(local_char), peg.char('@'), peg.many1(domain_char) });
        const res = p(rest) catch return "ERR ParseError";
        return std.fmt.bufPrint(response_buf, "OK {s}", .{res.matched}) catch return "ERR Format";
    } else if (std.mem.eql(u8, grammar, "HEX")) {
        const p = comptime peg.seq(.{ peg.char('#'), peg.hexDigit, peg.hexDigit, peg.hexDigit, peg.hexDigit, peg.hexDigit, peg.hexDigit });
        const res = p(rest) catch return "ERR ParseError";
        return std.fmt.bufPrint(response_buf, "OK {s}", .{res.matched}) catch return "ERR Format";
    } else if (std.mem.eql(u8, grammar, "PHONE")) {
        const p = comptime peg.seq(.{ peg.char('1'), peg.satisfy(isPhoneSecond), peg.manyN(peg.digit, 9) });
        const res = p(rest) catch return "ERR ParseError";
        return std.fmt.bufPrint(response_buf, "OK {s}", .{res.matched}) catch return "ERR Format";
    } else if (std.mem.eql(u8, grammar, "IDCARD")) {
        const p = comptime peg.seq(.{ peg.manyN(peg.digit, 17), peg.choice(.{ peg.digit, peg.char('X'), peg.char('x') }) });
        const res = p(rest) catch return "ERR ParseError";
        return std.fmt.bufPrint(response_buf, "OK {s}", .{res.matched}) catch return "ERR Format";
    } else if (std.mem.eql(u8, grammar, "URL")) {
        const p = comptime peg.seq(.{ peg.tag("http"), peg.opt(peg.char('s')), peg.tag("://"), peg.many1(peg.satisfy(isUrlChar)) });
        const res = p(rest) catch return "ERR ParseError";
        return std.fmt.bufPrint(response_buf, "OK {s}", .{res.matched}) catch return "ERR Format";
    } else if (std.mem.eql(u8, grammar, "IPV4")) {
        const p = comptime peg.seq(.{ peg.many1(peg.digit), peg.char('.'), peg.many1(peg.digit), peg.char('.'), peg.many1(peg.digit), peg.char('.'), peg.many1(peg.digit) });
        const res = p(rest) catch return "ERR ParseError";
        var octet_it = std.mem.splitScalar(u8, res.matched, '.');
        while (octet_it.next()) |octet| {
            const val = std.fmt.parseInt(u16, octet, 10) catch return "ERR ParseError";
            if (val > 255) return "ERR ParseError";
        }
        return std.fmt.bufPrint(response_buf, "OK {s}", .{res.matched}) catch return "ERR Format";
    } else if (std.mem.eql(u8, grammar, "DATE")) {
        const p = comptime peg.seq(.{ peg.manyN(peg.digit, 4), peg.char('-'), peg.manyN(peg.digit, 2), peg.char('-'), peg.manyN(peg.digit, 2) });
        const res = p(rest) catch return "ERR ParseError";
        const month = std.fmt.parseInt(u16, res.matched[5..7], 10) catch return "ERR ParseError";
        const day = std.fmt.parseInt(u16, res.matched[8..10], 10) catch return "ERR ParseError";
        if (month < 1 or month > 12 or day < 1 or day > 31) return "ERR ParseError";
        return std.fmt.bufPrint(response_buf, "OK {s}", .{res.matched}) catch return "ERR Format";
    } else if (std.mem.eql(u8, grammar, "ZIP")) {
        const p = comptime peg.manyN(peg.digit, 6);
        const res = p(rest) catch return "ERR ParseError";
        return std.fmt.bufPrint(response_buf, "OK {s}", .{res.matched}) catch return "ERR Format";
    } else if (std.mem.eql(u8, grammar, "JSON-FMT")) {
        var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
        defer arena.deinit();
        const allocator = arena.allocator();
        const out = json_tool.prettify(allocator, rest) catch return "ERR ParseError";
        return std.fmt.bufPrint(response_buf, "OK {s}", .{out}) catch return "ERR Format";
    } else if (std.mem.eql(u8, grammar, "JSON-MIN")) {
        var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
        defer arena.deinit();
        const allocator = arena.allocator();
        const out = json_tool.minify(allocator, rest) catch return "ERR ParseError";
        return std.fmt.bufPrint(response_buf, "OK {s}", .{out}) catch return "ERR Format";
    } else if (std.mem.eql(u8, grammar, "JSON-CSV")) {
        var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
        defer arena.deinit();
        const allocator = arena.allocator();
        const out = json_tool.toCsv(allocator, rest) catch return "ERR ParseError";
        return std.fmt.bufPrint(response_buf, "OK {s}", .{out}) catch return "ERR Format";
    } else if (std.mem.eql(u8, grammar, "JSON-VALIDATE")) {
        var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
        defer arena.deinit();
        const allocator = arena.allocator();
        const out = json_tool.validate(allocator, rest) catch return "ERR ParseError";
        return std.fmt.bufPrint(response_buf, "OK {s}", .{out}) catch return "ERR Format";
    } else if (std.mem.eql(u8, grammar, "SQL-FMT")) {
        var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
        defer arena.deinit();
        const allocator = arena.allocator();
        const out = sql_tool.formatSql(allocator, rest) catch return "ERR ParseError";
        return std.fmt.bufPrint(response_buf, "OK {s}", .{out}) catch return "ERR Format";
    }

    return "ERR UnknownGrammar";
}

pub fn main() !void {
    var socket: c.nng_socket = undefined;
    var rv = c.nng_rep0_open(&socket);
    if (rv != 0) {
        std.debug.print("Failed to open NNG socket: {d}\n", .{rv});
        return error.NngOpenFailed;
    }
    defer _ = c.nng_close(socket);

    rv = c.nng_listen(socket, "tcp://localhost:5555", null, 0);
    if (rv != 0) {
        std.debug.print("Failed to listen: {d}\n", .{rv});
        return error.NngListenFailed;
    }

    std.debug.print("PEG Server listening on tcp://localhost:5555\n", .{});
    std.debug.print("Protocol: <GRAMMAR> <input> -> OK <result> | ERR <reason>\n", .{});
    std.debug.print("Supported grammars: EXPR, IDENT, INT, EMAIL, HEX, PHONE, IDCARD, URL, IPV4, DATE, ZIP, JSON-FMT, JSON-MIN, JSON-CSV, JSON-VALIDATE, SQL-FMT\n", .{});
    std.debug.print("Press Ctrl+C to stop.\n", .{});

    var response_buf: [1024]u8 = undefined;

    while (true) {
        var buf: [*c]u8 = undefined;
        var sz: usize = undefined;
        rv = c.nng_recv(socket, @ptrCast(&buf), &sz, 0);
        if (rv != 0) {
            std.debug.print("Receive error: {d}\n", .{rv});
            continue;
        }

        const request = buf[0..sz];
        std.debug.print("REQ: {s}\n", .{request});

        const response = handleRequest(request, &response_buf);
        std.debug.print("RES: {s}\n", .{response});

        _ = c.nng_send(socket, @constCast(response.ptr), response.len, 0);
        c.nng_free(buf, sz);
    }
}

// ============================================================
// Server request handler tests
// ============================================================

test "handleRequest EXPR" {
    var buf: [1024]u8 = undefined;
    const res = handleRequest("EXPR 1 + 2 * 3", &buf);
    try std.testing.expectEqualStrings("OK 7", res);
}

test "handleRequest IDENT" {
    var buf: [1024]u8 = undefined;
    const res = handleRequest("IDENT foo123", &buf);
    try std.testing.expectEqualStrings("OK foo123", res);
}

test "handleRequest INT" {
    var buf: [1024]u8 = undefined;
    const res = handleRequest("INT -456", &buf);
    try std.testing.expectEqualStrings("OK -456", res);
}

test "handleRequest EMAIL" {
    var buf: [1024]u8 = undefined;
    const res = handleRequest("EMAIL user@example.com", &buf);
    try std.testing.expectEqualStrings("OK user@example.com", res);
}

test "handleRequest HEX" {
    var buf: [1024]u8 = undefined;
    const res = handleRequest("HEX #a1B2c3", &buf);
    try std.testing.expectEqualStrings("OK #a1B2c3", res);
}

test "handleRequest unknown grammar" {
    var buf: [1024]u8 = undefined;
    const res = handleRequest("UNKNOWN hello", &buf);
    try std.testing.expectEqualStrings("ERR UnknownGrammar", res);
}

test "handleRequest missing grammar" {
    var buf: [1024]u8 = undefined;
    const res = handleRequest("", &buf);
    try std.testing.expectEqualStrings("ERR MissingGrammar", res);
}

test "handleRequest parse error" {
    var buf: [1024]u8 = undefined;
    const res = handleRequest("EXPR 1 + + 2", &buf);
    try std.testing.expectEqualStrings("ERR ParseError", res);
}

test "handleRequest PHONE" {
    var buf: [1024]u8 = undefined;
    const res = handleRequest("PHONE 13800138000", &buf);
    try std.testing.expectEqualStrings("OK 13800138000", res);
}

test "handleRequest IDCARD" {
    var buf: [1024]u8 = undefined;
    const res = handleRequest("IDCARD 11010119900101123X", &buf);
    try std.testing.expectEqualStrings("OK 11010119900101123X", res);
}

test "handleRequest URL" {
    var buf: [1024]u8 = undefined;
    const res = handleRequest("URL https://example.com/path?q=1", &buf);
    try std.testing.expectEqualStrings("OK https://example.com/path?q=1", res);
}

test "handleRequest IPV4" {
    var buf: [1024]u8 = undefined;
    const res = handleRequest("IPV4 192.168.1.1", &buf);
    try std.testing.expectEqualStrings("OK 192.168.1.1", res);
}

test "handleRequest DATE" {
    var buf: [1024]u8 = undefined;
    const res = handleRequest("DATE 2024-06-09", &buf);
    try std.testing.expectEqualStrings("OK 2024-06-09", res);
}

test "handleRequest ZIP" {
    var buf: [1024]u8 = undefined;
    const res = handleRequest("ZIP 100000", &buf);
    try std.testing.expectEqualStrings("OK 100000", res);
}

test "handleRequest IPV4 out of range" {
    var buf: [1024]u8 = undefined;
    const res = handleRequest("IPV4 256.1.1.1", &buf);
    try std.testing.expectEqualStrings("ERR ParseError", res);
}

test "handleRequest DATE invalid month" {
    var buf: [1024]u8 = undefined;
    const res = handleRequest("DATE 2024-13-01", &buf);
    try std.testing.expectEqualStrings("ERR ParseError", res);
}
