const std = @import("std");
const peg = @import("peg");
const json_tool = @import("json_tool.zig");
const sql_tool = @import("sql_tool.zig");
const oschina_tools = @import("oschina_tools.zig");
const dsl_tool = @import("dsl_tool.zig");
const dev_tool = @import("dev_tool.zig");

fn printUsage() void {
    std.debug.print("Usage: peg <command> [options]\n\n", .{});
    std.debug.print("Commands:\n", .{});
    std.debug.print("  expr <expression>     Parse and evaluate arithmetic expression\n", .{});
    std.debug.print("  ident <input>         Parse identifier\n", .{});
    std.debug.print("  int <input>           Parse integer literal\n", .{});
    std.debug.print("  email <input>         Parse email-like address\n", .{});
    std.debug.print("  hex <input>           Parse hex color code\n", .{});
    std.debug.print("  phone <input>         Parse Chinese mobile phone number\n", .{});
    std.debug.print("  idcard <input>        Parse Chinese ID card number\n", .{});
    std.debug.print("  url <input>           Parse HTTP/HTTPS URL\n", .{});
    std.debug.print("  ipv4 <input>          Parse IPv4 address\n", .{});
    std.debug.print("  date <input>          Parse date (YYYY-MM-DD)\n", .{});
    std.debug.print("  zip <input>           Parse Chinese postal code (6 digits)\n", .{});
    std.debug.print("  json-fmt <input>      Pretty-print JSON\n", .{});
    std.debug.print("  json-min <input>      Minify JSON\n", .{});
    std.debug.print("  json-csv <input>      Convert JSON array to CSV\n", .{});
    std.debug.print("  json-validate <input> Validate JSON form fields (phone/email/idcard/url/ipv4/date/zip)\n", .{});
    std.debug.print("  sql-fmt <input>       Format SQL query\n", .{});
    std.debug.print("  uuid <input>          Validate UUID format\n", .{});
    std.debug.print("  cron <input>          Validate crontab expression\n", .{});
    std.debug.print("  url-parse <input>     Parse URL components\n", .{});
    std.debug.print("  text-stat <input>     Text statistics (chars/words/lines)\n", .{});
    std.debug.print("  dsl <input>           Data analysis DSL query on JSON\n", .{});
    std.debug.print("  review <path>         Code review for a file\n", .{});
    std.debug.print("  tdd                   Run all tests (TDD mode)\n", .{});
    std.debug.print("  refactor <path>       Simple refactoring suggestions\n", .{});
    std.debug.print("  file <path> <grammar> Parse file with specified grammar\n\n", .{});
    std.debug.print("Examples:\n", .{});
    std.debug.print("  peg expr \"1 + 2 * 3\"\n", .{});
    std.debug.print("  peg ident \"foo123\"\n", .{});
    std.debug.print("  peg hex \"#a1B2c3\"\n", .{});
    std.debug.print("  peg phone \"13800138000\"\n", .{});
    std.debug.print("  peg idcard \"110101199001011234\"\n", .{});
    std.debug.print("  peg file input.txt expr\n", .{});
}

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

fn runExpr(allocator: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: expr requires an expression argument\n", .{});
        return;
    }
    const slices = try allocator.alloc([]const u8, args.len);
    defer allocator.free(slices);
    for (args, 0..) |arg, i| {
        slices[i] = std.mem.sliceTo(arg, 0);
    }
    const expr = try std.mem.join(allocator, " ", slices);
    defer allocator.free(expr);

    const result = parseExpr(expr) catch {
        std.debug.print("ERR ParseError\n", .{});
        return;
    };
    std.debug.print("{s}\n", .{expr});
    std.debug.print("= {d}\n", .{result.value});
}

fn runIdent(_: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: ident requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    const p = peg.seq(.{ peg.alpha, peg.many(peg.alnum) });
    const res = p(input) catch {
        std.debug.print("ERR ParseError\n", .{});
        return;
    };
    std.debug.print("matched: {s}\n", .{res.matched});
    std.debug.print("rest: {s}\n", .{res.rest});
}

fn runInt(_: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: int requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    const p = peg.seq(.{ peg.opt(peg.char('-')), peg.many1(peg.digit) });
    const res = p(input) catch {
        std.debug.print("ERR ParseError\n", .{});
        return;
    };
    std.debug.print("matched: {s}\n", .{res.matched});
    std.debug.print("rest: {s}\n", .{res.rest});
}

fn runEmail(_: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: email requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    const local_char = comptime peg.choice(.{ peg.alnum, peg.char('.'), peg.char('_'), peg.char('-'), peg.char('+') });
    const domain_char = comptime peg.choice(.{ peg.alnum, peg.char('.') });
    const p = comptime peg.seq(.{ peg.many1(local_char), peg.char('@'), peg.many1(domain_char) });
    const res = p(input) catch {
        std.debug.print("ERR ParseError\n", .{});
        return;
    };
    std.debug.print("matched: {s}\n", .{res.matched});
    std.debug.print("rest: {s}\n", .{res.rest});
}

fn runHex(_: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: hex requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    const p = comptime peg.seq(.{ peg.char('#'), peg.hexDigit, peg.hexDigit, peg.hexDigit, peg.hexDigit, peg.hexDigit, peg.hexDigit });
    const res = p(input) catch {
        std.debug.print("ERR ParseError\n", .{});
        return;
    };
    std.debug.print("matched: {s}\n", .{res.matched});
    std.debug.print("rest: {s}\n", .{res.rest});
}

fn isPhoneSecond(ch: u8) bool { return ch >= '3' and ch <= '9'; }

fn runPhone(_: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: phone requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    const p = comptime peg.seq(.{ peg.char('1'), peg.satisfy(isPhoneSecond), peg.manyN(peg.digit, 9) });
    const res = p(input) catch {
        std.debug.print("ERR ParseError\n", .{});
        return;
    };
    std.debug.print("matched: {s}\n", .{res.matched});
    std.debug.print("rest: {s}\n", .{res.rest});
}

fn runIdcard(_: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: idcard requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    const p = comptime peg.seq(.{ peg.manyN(peg.digit, 17), peg.choice(.{ peg.digit, peg.char('X'), peg.char('x') }) });
    const res = p(input) catch {
        std.debug.print("ERR ParseError\n", .{});
        return;
    };
    std.debug.print("matched: {s}\n", .{res.matched});
    std.debug.print("rest: {s}\n", .{res.rest});
}

fn isUrlChar(ch: u8) bool {
    return peg.isAlnum(ch) or ch == '.' or ch == '-' or ch == '_' or ch == '/' or ch == '?' or ch == '&' or ch == '=' or ch == '%' or ch == '+' or ch == '#' or ch == '@' or ch == ':';
}

fn runUrl(_: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: url requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    const p = comptime peg.seq(.{ peg.tag("http"), peg.opt(peg.char('s')), peg.tag("://"), peg.many1(peg.satisfy(isUrlChar)) });
    const res = p(input) catch {
        std.debug.print("ERR ParseError\n", .{});
        return;
    };
    std.debug.print("matched: {s}\n", .{res.matched});
    std.debug.print("rest: {s}\n", .{res.rest});
}

fn runIpv4(_: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: ipv4 requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    const p = comptime peg.seq(.{ peg.many1(peg.digit), peg.char('.'), peg.many1(peg.digit), peg.char('.'), peg.many1(peg.digit), peg.char('.'), peg.many1(peg.digit) });
    const res = p(input) catch {
        std.debug.print("ERR ParseError\n", .{});
        return;
    };
    // Validate each octet is 0-255
    var it = std.mem.splitScalar(u8, res.matched, '.');
    while (it.next()) |octet| {
        const val = std.fmt.parseInt(u16, octet, 10) catch {
            std.debug.print("ERR ParseError\n", .{});
            return;
        };
        if (val > 255) {
            std.debug.print("ERR ParseError\n", .{});
            return;
        }
    }
    std.debug.print("matched: {s}\n", .{res.matched});
    std.debug.print("rest: {s}\n", .{res.rest});
}

fn runDate(_: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: date requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    const p = comptime peg.seq(.{ peg.manyN(peg.digit, 4), peg.char('-'), peg.manyN(peg.digit, 2), peg.char('-'), peg.manyN(peg.digit, 2) });
    const res = p(input) catch {
        std.debug.print("ERR ParseError\n", .{});
        return;
    };
    // Validate month (01-12) and day (01-31)
    const month = std.fmt.parseInt(u16, res.matched[5..7], 10) catch {
        std.debug.print("ERR ParseError\n", .{});
        return;
    };
    const day = std.fmt.parseInt(u16, res.matched[8..10], 10) catch {
        std.debug.print("ERR ParseError\n", .{});
        return;
    };
    if (month < 1 or month > 12 or day < 1 or day > 31) {
        std.debug.print("ERR ParseError\n", .{});
        return;
    }
    std.debug.print("matched: {s}\n", .{res.matched});
    std.debug.print("rest: {s}\n", .{res.rest});
}

fn runZip(_: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: zip requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    const p = comptime peg.manyN(peg.digit, 6);
    const res = p(input) catch {
        std.debug.print("ERR ParseError\n", .{});
        return;
    };
    std.debug.print("matched: {s}\n", .{res.matched});
    std.debug.print("rest: {s}\n", .{res.rest});
}

fn runJsonFmt(allocator: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: json-fmt requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    const out = json_tool.prettify(allocator, input) catch |e| {
        std.debug.print("ERR {s}\n", .{@errorName(e)});
        return;
    };
    defer allocator.free(out);
    std.debug.print("{s}\n", .{out});
}

fn runJsonMin(allocator: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: json-min requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    const out = json_tool.minify(allocator, input) catch |e| {
        std.debug.print("ERR {s}\n", .{@errorName(e)});
        return;
    };
    defer allocator.free(out);
    std.debug.print("{s}\n", .{out});
}

fn runJsonCsv(allocator: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: json-csv requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    const out = json_tool.toCsv(allocator, input) catch |e| {
        std.debug.print("ERR {s}\n", .{@errorName(e)});
        return;
    };
    defer allocator.free(out);
    std.debug.print("{s}\n", .{out});
}

fn runJsonValidate(allocator: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: json-validate requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    const out = json_tool.validate(allocator, input) catch |e| {
        std.debug.print("FAIL {s}\n", .{@errorName(e)});
        return;
    };
    defer allocator.free(out);
    std.debug.print("{s}\n", .{out});
}

fn runSqlFmt(allocator: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: sql-fmt requires an input argument\n", .{});
        return;
    }
    const slices = try allocator.alloc([]const u8, args.len);
    defer allocator.free(slices);
    for (args, 0..) |arg, i| {
        slices[i] = std.mem.sliceTo(arg, 0);
    }
    const input = try std.mem.join(allocator, " ", slices);
    defer allocator.free(input);
    const out = sql_tool.formatSql(allocator, input) catch |e| {
        std.debug.print("ERR {s}\n", .{@errorName(e)});
        return;
    };
    defer allocator.free(out);
    std.debug.print("{s}\n", .{out});
}

fn runUuid(_: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: uuid requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    if (oschina_tools.validateUuid(input)) {
        std.debug.print("OK Valid UUID\n", .{});
    } else {
        std.debug.print("ERR Invalid UUID\n", .{});
    }
}

fn runCron(_: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: cron requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    if (oschina_tools.validateCron(input)) {
        std.debug.print("OK Valid crontab\n", .{});
    } else {
        std.debug.print("ERR Invalid crontab\n", .{});
    }
}

fn runUrlParse(allocator: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: url-parse requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    var parts = oschina_tools.parseUrl(allocator, input) catch |e| {
        std.debug.print("ERR {s}\n", .{@errorName(e)});
        return;
    };
    defer parts.deinit(allocator);
    std.debug.print("scheme: {s}\n", .{parts.scheme});
    std.debug.print("host: {s}\n", .{parts.host});
    if (parts.path) |p| std.debug.print("path: {s}\n", .{p});
    if (parts.query) |q| std.debug.print("query: {s}\n", .{q});
    if (parts.fragment) |f| std.debug.print("fragment: {s}\n", .{f});
}

fn runTextStat(_: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: text-stat requires an input argument\n", .{});
        return;
    }
    const input = std.mem.sliceTo(args[0], 0);
    const stats = oschina_tools.textStat(input);
    std.debug.print("chars: {d}\n", .{stats.chars});
    std.debug.print("words: {d}\n", .{stats.words});
    std.debug.print("lines: {d}\n", .{stats.lines});
}

fn runDsl(allocator: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 2) {
        std.debug.print("Error: dsl requires <query> and <json> arguments\n", .{});
        return;
    }
    const query = std.mem.sliceTo(args[0], 0);
    const json_input = std.mem.sliceTo(args[1], 0);
    const out = dsl_tool.execute(allocator, query, json_input) catch |e| {
        std.debug.print("ERR {s}\n", .{@errorName(e)});
        return;
    };
    defer allocator.free(out);
    std.debug.print("{s}\n", .{out});
}

fn runReview(allocator: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: review requires a file path\n", .{});
        return;
    }
    const path = std.mem.sliceTo(args[0], 0);
    try dev_tool.reviewFile(allocator, path);
}

fn runTdd() !void {
    try dev_tool.runTdd();
}

fn runRefactor(allocator: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 1) {
        std.debug.print("Error: refactor requires a file path\n", .{});
        return;
    }
    const path = std.mem.sliceTo(args[0], 0);
    try dev_tool.suggestRefactor(allocator, path);
}

const c = @cImport({
    @cInclude("stdio.h");
    @cInclude("stdlib.h");
});

fn runFile(allocator: std.mem.Allocator, args: []const [*:0]const u8) !void {
    if (args.len < 2) {
        std.debug.print("Error: file requires <path> and <grammar> arguments\n", .{});
        return;
    }
    const path = std.mem.sliceTo(args[0], 0);
    const grammar = std.mem.sliceTo(args[1], 0);

    const file = c.fopen(path.ptr, "r");
    if (file == null) {
        std.debug.print("ERR FileNotFound\n", .{});
        return;
    }
    defer _ = c.fclose(file);

    _ = c.fseek(file, 0, c.SEEK_END);
    const size = c.ftell(file);
    if (size < 0) {
        std.debug.print("ERR ReadFailed\n", .{});
        return;
    }
    _ = c.fseek(file, 0, c.SEEK_SET);

    const buf = try allocator.alloc(u8, @intCast(size));
    defer allocator.free(buf);

    const read_size = c.fread(buf.ptr, 1, @intCast(size), file);
    if (read_size != @as(c_ulong, @intCast(size))) {
        std.debug.print("ERR ReadFailed\n", .{});
        return;
    }
    const content = buf;

    if (std.mem.eql(u8, grammar, "expr")) {
        const result = parseExpr(content) catch {
            std.debug.print("ERR ParseError\n", .{});
            return;
        };
        std.debug.print("= {d}\n", .{result.value});
    } else if (std.mem.eql(u8, grammar, "ident")) {
        const p = peg.seq(.{ peg.alpha, peg.many(peg.alnum) });
        const res = p(content) catch {
            std.debug.print("ERR ParseError\n", .{});
            return;
        };
        std.debug.print("matched: {s}\n", .{res.matched});
    } else if (std.mem.eql(u8, grammar, "int")) {
        const p = peg.seq(.{ peg.opt(peg.char('-')), peg.many1(peg.digit) });
        const res = p(content) catch {
            std.debug.print("ERR ParseError\n", .{});
            return;
        };
        std.debug.print("matched: {s}\n", .{res.matched});
    } else {
        std.debug.print("ERR UnknownGrammar: {s}\n", .{grammar});
    }
}

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    const args = init.minimal.args.vector;

    if (args.len < 2) {
        printUsage();
        return;
    }

    const command = std.mem.sliceTo(args[1], 0);
    const command_args = if (args.len > 2) args[2..] else &[_][*:0]const u8{};

    if (std.mem.eql(u8, command, "expr")) {
        try runExpr(allocator, command_args);
    } else if (std.mem.eql(u8, command, "ident")) {
        try runIdent(allocator, command_args);
    } else if (std.mem.eql(u8, command, "int")) {
        try runInt(allocator, command_args);
    } else if (std.mem.eql(u8, command, "email")) {
        try runEmail(allocator, command_args);
    } else if (std.mem.eql(u8, command, "hex")) {
        try runHex(allocator, command_args);
    } else if (std.mem.eql(u8, command, "phone")) {
        try runPhone(allocator, command_args);
    } else if (std.mem.eql(u8, command, "idcard")) {
        try runIdcard(allocator, command_args);
    } else if (std.mem.eql(u8, command, "url")) {
        try runUrl(allocator, command_args);
    } else if (std.mem.eql(u8, command, "ipv4")) {
        try runIpv4(allocator, command_args);
    } else if (std.mem.eql(u8, command, "date")) {
        try runDate(allocator, command_args);
    } else if (std.mem.eql(u8, command, "zip")) {
        try runZip(allocator, command_args);
    } else if (std.mem.eql(u8, command, "json-fmt")) {
        try runJsonFmt(allocator, command_args);
    } else if (std.mem.eql(u8, command, "json-min")) {
        try runJsonMin(allocator, command_args);
    } else if (std.mem.eql(u8, command, "json-csv")) {
        try runJsonCsv(allocator, command_args);
    } else if (std.mem.eql(u8, command, "json-validate")) {
        try runJsonValidate(allocator, command_args);
    } else if (std.mem.eql(u8, command, "sql-fmt")) {
        try runSqlFmt(allocator, command_args);
    } else if (std.mem.eql(u8, command, "uuid")) {
        try runUuid(allocator, command_args);
    } else if (std.mem.eql(u8, command, "cron")) {
        try runCron(allocator, command_args);
    } else if (std.mem.eql(u8, command, "url-parse")) {
        try runUrlParse(allocator, command_args);
    } else if (std.mem.eql(u8, command, "text-stat")) {
        try runTextStat(allocator, command_args);
    } else if (std.mem.eql(u8, command, "dsl")) {
        try runDsl(allocator, command_args);
    } else if (std.mem.eql(u8, command, "review")) {
        try runReview(allocator, command_args);
    } else if (std.mem.eql(u8, command, "tdd")) {
        try runTdd();
    } else if (std.mem.eql(u8, command, "refactor")) {
        try runRefactor(allocator, command_args);
    } else if (std.mem.eql(u8, command, "file")) {
        try runFile(allocator, command_args);
    } else if (std.mem.eql(u8, command, "help") or std.mem.eql(u8, command, "--help") or std.mem.eql(u8, command, "-h")) {
        printUsage();
    } else {
        std.debug.print("Error: unknown command '{s}'\n", .{command});
        printUsage();
    }
}

// ============================================================
// CLI parser tests
// ============================================================

test "parseExpr simple addition" {
    const res = try parseExpr("1 + 2");
    try std.testing.expectEqual(@as(i64, 3), res.value);
}

test "parseExpr multiplication precedence" {
    const res = try parseExpr("1 + 2 * 3");
    try std.testing.expectEqual(@as(i64, 7), res.value);
}

test "parseExpr parentheses" {
    const res = try parseExpr("(1 + 2) * 3");
    try std.testing.expectEqual(@as(i64, 9), res.value);
}

test "parseExpr division" {
    const res = try parseExpr("10 / 3");
    try std.testing.expectEqual(@as(i64, 3), res.value);
}

test "parseExpr subtraction" {
    const res = try parseExpr("10 - 3 - 2");
    try std.testing.expectEqual(@as(i64, 5), res.value);
}

test "parseFactor number" {
    const res = try parseFactor("42");
    try std.testing.expectEqual(@as(i64, 42), res.value);
}

test "parseFactor parens" {
    const res = try parseFactor("( 7 )");
    try std.testing.expectEqual(@as(i64, 7), res.value);
}

test "parseTerm multiplication" {
    const res = try parseTerm("2 * 3 * 4");
    try std.testing.expectEqual(@as(i64, 24), res.value);
}

test "parseNumber digits" {
    const res = try parseNumber("123abc");
    try std.testing.expectEqual(@as(i64, 123), res.value);
    try std.testing.expectEqualStrings("abc", res.rest);
}
