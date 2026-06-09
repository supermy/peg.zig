const std = @import("std");
const peg = @import("peg");

/// Validate UUID v4 format: xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
pub fn validateUuid(input: []const u8) bool {
    const hex = comptime peg.choice(.{ peg.digit, peg.satisfy(isHexLower), peg.satisfy(isHexUpper) });
    const p = comptime peg.seq(.{
        peg.manyN(hex, 8), peg.char('-'),
        peg.manyN(hex, 4), peg.char('-'),
        peg.manyN(hex, 4), peg.char('-'),
        peg.manyN(hex, 4), peg.char('-'),
        peg.manyN(hex, 12),
    });
    const res = p(input) catch return false;
    return res.rest.len == 0;
}

/// Validate crontab expression: min hour day month weekday
pub fn validateCron(input: []const u8) bool {
    // A cron field can be: * , number, number-number, */number, number-number/number
    const cron_field_char = comptime peg.choice(.{ peg.digit, peg.char('*'), peg.char(','), peg.char('-'), peg.char('/') });
    const field = comptime peg.many1(cron_field_char);
    const p = comptime peg.seq(.{
        field, peg.space,
        field, peg.space,
        field, peg.space,
        field, peg.space,
        field,
    });
    const res = p(input) catch return false;
    return res.rest.len == 0;
}

/// Simple URL parser: extracts scheme, host, path, query, fragment
pub fn parseUrl(allocator: std.mem.Allocator, input: []const u8) !UrlParts {
    // Basic validation: scheme://host/path?query#fragment
    const scheme_char = comptime peg.choice(.{ peg.alpha, peg.char('+'), peg.char('-'), peg.char('.') });
    const host_char = comptime peg.choice(.{ peg.alnum, peg.char('.'), peg.char('-'), peg.char(':') });
    const path_char = comptime peg.choice(.{ peg.alnum, peg.char('/'), peg.char('.'), peg.char('-'), peg.char('_'), peg.char('~') });
    const query_char = comptime peg.choice(.{ peg.alnum, peg.char('&'), peg.char('='), peg.char('?') });

    const p = comptime peg.seq(.{
        peg.many1(scheme_char), peg.tag("://"),
        peg.many1(host_char),
        peg.opt(peg.seq(.{ peg.char('/'), peg.many1(path_char) })),
        peg.opt(peg.seq(.{ peg.char('?'), peg.many1(query_char) })),
        peg.opt(peg.seq(.{ peg.char('#'), peg.many1(path_char) })),
    });

    const res = p(input) catch return error.ParseError;
    if (res.rest.len != 0) return error.ParseError;

    var parts = UrlParts{
        .scheme = undefined,
        .host = undefined,
        .path = null,
        .query = null,
        .fragment = null,
    };

    // Simple extraction by scanning for delimiters
    const after_scheme = std.mem.indexOf(u8, input, "://") orelse return error.ParseError;
    parts.scheme = try allocator.dupe(u8, input[0..after_scheme]);
    errdefer allocator.free(parts.scheme);

    const after_host_start = after_scheme + 3;
    var end = after_host_start;
    while (end < input.len and input[end] != '/' and input[end] != '?' and input[end] != '#') end += 1;
    parts.host = try allocator.dupe(u8, input[after_host_start..end]);
    errdefer allocator.free(parts.host);

    if (end < input.len and input[end] == '/') {
        const path_start = end;
        var path_end = path_start + 1;
        while (path_end < input.len and input[path_end] != '?' and input[path_end] != '#') path_end += 1;
        parts.path = try allocator.dupe(u8, input[path_start..path_end]);
        end = path_end;
    }

    if (end < input.len and input[end] == '?') {
        const query_start = end;
        var query_end = query_start + 1;
        while (query_end < input.len and input[query_end] != '#') query_end += 1;
        parts.query = try allocator.dupe(u8, input[query_start..query_end]);
        end = query_end;
    }

    if (end < input.len and input[end] == '#') {
        parts.fragment = try allocator.dupe(u8, input[end..]);
    }

    return parts;
}

pub const UrlParts = struct {
    scheme: []const u8,
    host: []const u8,
    path: ?[]const u8,
    query: ?[]const u8,
    fragment: ?[]const u8,

    pub fn deinit(self: *UrlParts, allocator: std.mem.Allocator) void {
        allocator.free(self.scheme);
        allocator.free(self.host);
        if (self.path) |p| allocator.free(p);
        if (self.query) |q| allocator.free(q);
        if (self.fragment) |f| allocator.free(f);
    }
};

/// Text statistics: chars, words, lines
pub fn textStat(input: []const u8) TextStats {
    var stats = TextStats{ .chars = input.len, .words = 0, .lines = 0 };
    var in_word = false;
    for (input) |c| {
        if (c == '\n') stats.lines += 1;
        if (peg.isAlnum(c)) {
            if (!in_word) {
                in_word = true;
                stats.words += 1;
            }
        } else {
            in_word = false;
        }
    }
    if (input.len > 0 and input[input.len - 1] != '\n') stats.lines += 1;
    return stats;
}

pub const TextStats = struct {
    chars: usize,
    words: usize,
    lines: usize,
};

/// Validate URL format (basic check)
pub fn validateUrl(input: []const u8) bool {
    // Use PEG-based validation without memory allocation
    const scheme_char = comptime peg.choice(.{ peg.alpha, peg.char('+'), peg.char('-'), peg.char('.') });
    const host_char = comptime peg.choice(.{ peg.alnum, peg.char('.'), peg.char('-'), peg.char(':') });
    const path_char = comptime peg.choice(.{ peg.alnum, peg.char('/'), peg.char('.'), peg.char('-'), peg.char('_'), peg.char('~') });
    const query_char = comptime peg.choice(.{ peg.alnum, peg.char('&'), peg.char('='), peg.char('?') });

    const p = comptime peg.seq(.{
        peg.many1(scheme_char), peg.tag("://"),
        peg.many1(host_char),
        peg.opt(peg.seq(.{ peg.char('/'), peg.many1(path_char) })),
        peg.opt(peg.seq(.{ peg.char('?'), peg.many1(query_char) })),
        peg.opt(peg.seq(.{ peg.char('#'), peg.many1(path_char) })),
    });
    const res = p(input) catch return false;
    return res.rest.len == 0;
}

fn isHexLower(c: u8) bool { return c >= 'a' and c <= 'f'; }
fn isHexUpper(c: u8) bool { return c >= 'A' and c <= 'F'; }

// ============================================================
// Tests
// ============================================================

test "validate uuid" {
    try std.testing.expect(validateUuid("550e8400-e29b-41d4-a716-446655440000"));
    try std.testing.expect(!validateUuid("550e8400-e29b-41d4-a716"));
}

test "validate cron" {
    try std.testing.expect(validateCron("0 2 * * *"));
    try std.testing.expect(validateCron("*/5 9-17 * * 1-5"));
    try std.testing.expect(!validateCron("invalid"));
}

test "parse url" {
    const allocator = std.testing.allocator;
    var parts = try parseUrl(allocator, "https://example.com:8080/path?query=1#frag");
    defer parts.deinit(allocator);
    try std.testing.expectEqualStrings("https", parts.scheme);
    try std.testing.expectEqualStrings("example.com:8080", parts.host);
    try std.testing.expectEqualStrings("/path", parts.path.?);
    try std.testing.expectEqualStrings("?query=1", parts.query.?);
    try std.testing.expectEqualStrings("#frag", parts.fragment.?);
}

test "text stat" {
    const stats = textStat("Hello world\nLine two\n");
    try std.testing.expectEqual(@as(usize, 21), stats.chars);
    try std.testing.expectEqual(@as(usize, 4), stats.words);
    try std.testing.expectEqual(@as(usize, 2), stats.lines);
}
