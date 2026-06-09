const std = @import("std");
const peg = @import("peg");
const json = std.json;

pub const JsonError = error{
    InvalidJson,
    NotArray,
    EmptyArray,
};

/// Parse JSON string into std.json.Value
/// Caller must call deinit() on the returned Parsed(Value) when done
pub fn parse(allocator: std.mem.Allocator, input: []const u8) !json.Parsed(json.Value) {
    return try json.parseFromSlice(json.Value, allocator, input, .{});
}

/// Pretty-print JSON with indentation
pub fn prettify(allocator: std.mem.Allocator, input: []const u8) ![]const u8 {
    const parsed = try json.parseFromSlice(json.Value, allocator, input, .{});
    defer parsed.deinit();

    var buf = std.array_list.AlignedManaged(u8, null).init(allocator);
    defer buf.deinit();

    try stringifyPretty(parsed.value, &buf, 0);
    return try buf.toOwnedSlice();
}

/// Minify JSON by removing unnecessary whitespace
pub fn minify(allocator: std.mem.Allocator, input: []const u8) ![]const u8 {
    const parsed = try json.parseFromSlice(json.Value, allocator, input, .{});
    defer parsed.deinit();

    var buf = std.array_list.AlignedManaged(u8, null).init(allocator);
    defer buf.deinit();

    try stringifyMinify(parsed.value, &buf);
    return try buf.toOwnedSlice();
}

/// Convert JSON array of objects to CSV
pub fn toCsv(allocator: std.mem.Allocator, input: []const u8) ![]const u8 {
    const parsed = try json.parseFromSlice(json.Value, allocator, input, .{});
    defer parsed.deinit();

    if (parsed.value != .array) return JsonError.NotArray;
    const arr = parsed.value.array;
    if (arr.items.len == 0) return JsonError.EmptyArray;

    var buf = std.array_list.AlignedManaged(u8, null).init(allocator);
    defer buf.deinit();

    // Extract headers from first object
    const first = arr.items[0];
    if (first != .object) return JsonError.NotArray;

    // Collect keys from first object to establish column order
    var keys = std.array_list.AlignedManaged([]const u8, null).init(allocator);
    defer keys.deinit();

    var first_it = first.object.iterator();
    var first_col: usize = 0;
    while (first_it.next()) |entry| {
        if (first_col > 0) try buf.append(',');
        try writeCsvField(&buf, entry.key_ptr.*);
        try keys.append(entry.key_ptr.*);
        first_col += 1;
    }
    try buf.append('\n');

    // Extract rows using first object's key order
    for (arr.items) |item| {
        if (item != .object) continue;
        for (keys.items, 0..) |key, col| {
            if (col > 0) try buf.append(',');
            const val = item.object.get(key) orelse json.Value.null;
            try writeJsonValueCsv(&buf, val);
        }
        try buf.append('\n');
    }

    return try buf.toOwnedSlice();
}

/// Validate JSON object fields using PEG parsers
/// Returns a JSON string with { "field": { "pass": true/false, "errmsg": "..." } }
pub fn validate(allocator: std.mem.Allocator, input: []const u8) ![]const u8 {
    const parsed = try json.parseFromSlice(json.Value, allocator, input, .{});
    defer parsed.deinit();

    if (parsed.value != .object) {
        return JsonError.InvalidJson;
    }

    var result = std.array_list.AlignedManaged(u8, null).init(allocator);
    defer result.deinit();
    try result.append('{');

    var it = parsed.value.object.iterator();
    var first: bool = true;
    while (it.next()) |entry| {
        const key = entry.key_ptr.*;
        const val = entry.value_ptr.*;
        const errmsg = validateField(key, val);

        if (!first) try result.append(',');
        first = false;

        try result.append('"');
        try result.appendSlice(key);
        try result.appendSlice("\":{");
        try result.appendSlice("\"pass\":");
        try result.appendSlice(if (errmsg == null) "true" else "false");
        try result.appendSlice(",\"errmsg\":\"");
        if (errmsg) |e| {
            // Escape quotes in error message
            for (e) |c| {
                if (c == '"') try result.appendSlice("\\\"") else try result.append(c);
            }
        }
        try result.append('"');
        try result.append('}');
    }

    try result.append('}');
    return try result.toOwnedSlice();
}

/// Returns null if valid, or error message string if invalid
fn validateField(key: []const u8, val: json.Value) ?[]const u8 {
    if (std.mem.eql(u8, key, "phone")) {
        if (val != .string) return "phone must be string";
        const p = comptime peg.seq(.{ peg.char('1'), peg.satisfy(isPhoneSecond), peg.manyN(peg.digit, 9) });
        const res = p(val.string) catch return "Invalid phone format";
        if (res.rest.len != 0) return "Invalid phone format";
        return null;
    } else if (std.mem.eql(u8, key, "email")) {
        if (val != .string) return "email must be string";
        const local_char = comptime peg.choice(.{ peg.alnum, peg.char('.'), peg.char('_'), peg.char('-'), peg.char('+') });
        const domain_char = comptime peg.choice(.{ peg.alnum, peg.char('.') });
        const p = comptime peg.seq(.{ peg.many1(local_char), peg.char('@'), peg.many1(domain_char) });
        const res = p(val.string) catch return "Invalid email format";
        if (res.rest.len != 0) return "Invalid email format";
        return null;
    } else if (std.mem.eql(u8, key, "idcard")) {
        if (val != .string) return "idcard must be string";
        const p = comptime peg.seq(.{ peg.manyN(peg.digit, 17), peg.choice(.{ peg.digit, peg.char('X'), peg.char('x') }) });
        const res = p(val.string) catch return "Invalid idcard format";
        if (res.rest.len != 0) return "Invalid idcard format";
        return null;
    } else if (std.mem.eql(u8, key, "url")) {
        if (val != .string) return "url must be string";
        const p = comptime peg.seq(.{ peg.tag("http"), peg.opt(peg.char('s')), peg.tag("://"), peg.many1(peg.satisfy(isUrlChar)) });
        const res = p(val.string) catch return "Invalid url format";
        if (res.rest.len != 0) return "Invalid url format";
        return null;
    } else if (std.mem.eql(u8, key, "ipv4")) {
        if (val != .string) return "ipv4 must be string";
        const p = comptime peg.seq(.{ peg.many1(peg.digit), peg.char('.'), peg.many1(peg.digit), peg.char('.'), peg.many1(peg.digit), peg.char('.'), peg.many1(peg.digit) });
        const res = p(val.string) catch return "Invalid ipv4 format";
        if (res.rest.len != 0) return "Invalid ipv4 format";
        var octet_it = std.mem.splitScalar(u8, res.matched, '.');
        while (octet_it.next()) |octet| {
            const v = std.fmt.parseInt(u16, octet, 10) catch return "Invalid ipv4 format";
            if (v > 255) return "Invalid ipv4 format";
        }
        return null;
    } else if (std.mem.eql(u8, key, "date")) {
        if (val != .string) return "date must be string";
        const p = comptime peg.seq(.{ peg.manyN(peg.digit, 4), peg.char('-'), peg.manyN(peg.digit, 2), peg.char('-'), peg.manyN(peg.digit, 2) });
        const res = p(val.string) catch return "Invalid date format";
        if (res.rest.len != 0) return "Invalid date format";
        const month = std.fmt.parseInt(u16, res.matched[5..7], 10) catch return "Invalid date format";
        const day = std.fmt.parseInt(u16, res.matched[8..10], 10) catch return "Invalid date format";
        if (month < 1 or month > 12 or day < 1 or day > 31) return "Invalid date format";
        return null;
    } else if (std.mem.eql(u8, key, "zip")) {
        if (val != .string) return "zip must be string";
        const p = comptime peg.manyN(peg.digit, 6);
        const res = p(val.string) catch return "Invalid zip format";
        if (res.rest.len != 0) return "Invalid zip format";
        return null;
    }
    return null;
}

fn isPhoneSecond(c: u8) bool { return c >= '3' and c <= '9'; }

fn isUrlChar(c: u8) bool {
    return peg.isAlnum(c) or c == '.' or c == '-' or c == '_' or c == '/' or c == '?' or c == '&' or c == '=' or c == '%' or c == '+' or c == '#' or c == '@' or c == ':';
}

fn writeJsonString(buf: *std.array_list.AlignedManaged(u8, null), s: []const u8) !void {
    try buf.append('"');
    for (s) |c| {
        switch (c) {
            '\\' => try buf.appendSlice("\\\\"),
            '"' => try buf.appendSlice("\\\""),
            '\n' => try buf.appendSlice("\\n"),
            '\r' => try buf.appendSlice("\\r"),
            '\t' => try buf.appendSlice("\\t"),
            else => {
                if (c < 0x20) {
                    try buf.appendSlice("\\u00");
                    const hi: u8 = c >> 4;
                    const lo: u8 = c & 0x0f;
                    try buf.append(if (hi < 10) '0' + hi else 'a' + (hi - 10));
                    try buf.append(if (lo < 10) '0' + lo else 'a' + (lo - 10));
                } else {
                    try buf.append(c);
                }
            },
        }
    }
    try buf.append('"');
}

fn writeCsvField(buf: *std.array_list.AlignedManaged(u8, null), field: []const u8) !void {
    try buf.append('"');
    for (field) |c| {
        if (c == '"') try buf.appendSlice("\"\"") else try buf.append(c);
    }
    try buf.append('"');
}

fn writeJsonValueCsv(buf: *std.array_list.AlignedManaged(u8, null), val: json.Value) !void {
    switch (val) {
        .null => try buf.appendSlice(""),
        .bool => |b| try buf.appendSlice(if (b) "true" else "false"),
        .integer => |i| try buf.print("{d}", .{i}),
        .float => |f| try buf.print("{d}", .{f}),
        .number_string => |s| try buf.appendSlice(s),
        .string => |s| try writeCsvField(buf, s),
        .array, .object => try buf.appendSlice("[complex]"),
    }
}

fn stringifyPretty(val: json.Value, buf: *std.array_list.AlignedManaged(u8, null), indent: usize) !void {
    const spaces = "    ";
    switch (val) {
        .null => try buf.appendSlice("null"),
        .bool => |b| try buf.appendSlice(if (b) "true" else "false"),
        .integer => |i| try buf.print("{d}", .{i}),
        .float => |f| try buf.print("{d}", .{f}),
        .number_string => |s| try buf.appendSlice(s),
        .string => |s| try writeJsonString(buf, s),
        .array => |arr| {
            try buf.appendSlice("[\n");
            for (arr.items, 0..) |item, i| {
                for (0..indent + 1) |_| try buf.appendSlice(spaces);
                try stringifyPretty(item, buf, indent + 1);
                if (i < arr.items.len - 1) try buf.append(',');
                try buf.append('\n');
            }
            for (0..indent) |_| try buf.appendSlice(spaces);
            try buf.append(']');
        },
        .object => |obj| {
            try buf.appendSlice("{\n");
            var it = obj.iterator();
            var i: usize = 0;
            const len = obj.count();
            while (it.next()) |entry| {
                for (0..indent + 1) |_| try buf.appendSlice(spaces);
                try writeJsonString(buf, entry.key_ptr.*);
                try buf.appendSlice(": ");
                try stringifyPretty(entry.value_ptr.*, buf, indent + 1);
                if (i < len - 1) try buf.append(',');
                try buf.append('\n');
                i += 1;
            }
            for (0..indent) |_| try buf.appendSlice(spaces);
            try buf.append('}');
        },
    }
}

fn stringifyMinify(val: json.Value, buf: *std.array_list.AlignedManaged(u8, null)) !void {
    switch (val) {
        .null => try buf.appendSlice("null"),
        .bool => |b| try buf.appendSlice(if (b) "true" else "false"),
        .integer => |i| try buf.print("{d}", .{i}),
        .float => |f| try buf.print("{d}", .{f}),
        .number_string => |s| try buf.appendSlice(s),
        .string => |s| try writeJsonString(buf, s),
        .array => |arr| {
            try buf.append('[');
            for (arr.items, 0..) |item, i| {
                try stringifyMinify(item, buf);
                if (i < arr.items.len - 1) try buf.append(',');
            }
            try buf.append(']');
        },
        .object => |obj| {
            try buf.append('{');
            var it = obj.iterator();
            var i: usize = 0;
            const len = obj.count();
            while (it.next()) |entry| {
                try writeJsonString(buf, entry.key_ptr.*);
                try buf.appendSlice(":");
                try stringifyMinify(entry.value_ptr.*, buf);
                if (i < len - 1) try buf.append(',');
                i += 1;
            }
            try buf.append('}');
        },
    }
}

// ============================================================
// JSON tool tests
// ============================================================

test "json prettify" {
    const allocator = std.testing.allocator;
    const input = "{\"name\":\"Alice\",\"age\":30}";
    const out = try prettify(allocator, input);
    defer allocator.free(out);
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "\"name\""));
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "\n"));
}

test "json minify" {
    const allocator = std.testing.allocator;
    const input = "{ \"name\" : \"Alice\" , \"age\" : 30 }";
    const out = try minify(allocator, input);
    defer allocator.free(out);
    try std.testing.expectEqualStrings("{\"name\":\"Alice\",\"age\":30}", out);
}

test "json to csv" {
    const allocator = std.testing.allocator;
    const input = "[{\"name\":\"Alice\",\"age\":30},{\"name\":\"Bob\",\"age\":25}]";
    const out = try toCsv(allocator, input);
    defer allocator.free(out);
    try std.testing.expect(std.mem.startsWith(u8, out, "\"name\",\"age\"\n"));
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "\"Alice\",30"));
}

test "json validate phone" {
    const allocator = std.testing.allocator;
    const input = "{\"phone\":\"13800138000\"}";
    const out = try validate(allocator, input);
    defer allocator.free(out);
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "\"pass\":true"));
}

test "json validate invalid phone" {
    const allocator = std.testing.allocator;
    const input = "{\"phone\":\"12800138000\"}";
    const out = try validate(allocator, input);
    defer allocator.free(out);
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "\"pass\":false"));
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "Invalid phone format"));
}

test "json validate email" {
    const allocator = std.testing.allocator;
    const input = "{\"email\":\"alice@example.com\"}";
    const out = try validate(allocator, input);
    defer allocator.free(out);
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "\"pass\":true"));
}

test "json validate idcard" {
    const allocator = std.testing.allocator;
    const input = "{\"idcard\":\"11010119900101123X\"}";
    const out = try validate(allocator, input);
    defer allocator.free(out);
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "\"pass\":true"));
}

test "json validate url" {
    const allocator = std.testing.allocator;
    const input = "{\"url\":\"https://example.com/path\"}";
    const out = try validate(allocator, input);
    defer allocator.free(out);
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "\"pass\":true"));
}

test "json validate ipv4" {
    const allocator = std.testing.allocator;
    const input = "{\"ipv4\":\"192.168.1.1\"}";
    const out = try validate(allocator, input);
    defer allocator.free(out);
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "\"pass\":true"));
}

test "json validate date" {
    const allocator = std.testing.allocator;
    const input = "{\"date\":\"2024-06-09\"}";
    const out = try validate(allocator, input);
    defer allocator.free(out);
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "\"pass\":true"));
}

test "json validate zip" {
    const allocator = std.testing.allocator;
    const input = "{\"zip\":\"100000\"}";
    const out = try validate(allocator, input);
    defer allocator.free(out);
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "\"pass\":true"));
}
