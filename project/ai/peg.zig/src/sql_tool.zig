const std = @import("std");

pub fn formatSql(allocator: std.mem.Allocator, input: []const u8) ![]const u8 {
    // Simple tokenizer by whitespace
    var tokens = std.array_list.AlignedManaged([]const u8, null).init(allocator);
    defer {
        for (tokens.items) |t| allocator.free(t);
        tokens.deinit();
    }

    var it = std.mem.splitScalar(u8, input, ' ');
    while (it.next()) |raw| {
        if (raw.len == 0) continue;
        const t = try allocator.dupe(u8, raw);
        try tokens.append(t);
    }

    var buf = std.array_list.AlignedManaged(u8, null).init(allocator);
    defer buf.deinit();

    var indent: usize = 0;
    var prev_newline = true;

    for (tokens.items, 0..) |token, i| {
        const upper = try std.ascii.allocUpperString(allocator, token);
        defer allocator.free(upper);

        const next_token = if (i + 1 < tokens.items.len) tokens.items[i + 1] else null;

        if (isKeywordStart(upper)) {
            if (!prev_newline) try buf.append('\n');
            try writeIndent(&buf, indent);
            try buf.appendSlice(token);
            prev_newline = false;
        } else if (std.mem.eql(u8, upper, "(")) {
            try buf.append(' ');
            try buf.append('(');
            indent += 1;
            prev_newline = false;
        } else if (std.mem.eql(u8, upper, ")")) {
            if (indent > 0) indent -= 1;
            try buf.append(')');
            prev_newline = false;
        } else if (std.mem.eql(u8, upper, ",")) {
            try buf.append(',');
            prev_newline = false;
        } else if (std.mem.eql(u8, upper, ";")) {
            try buf.append(';');
            try buf.append('\n');
            indent = 0;
            prev_newline = true;
        } else {
            if (!prev_newline) try buf.append(' ');
            try buf.appendSlice(token);
            prev_newline = false;
        }

        if (try isKeywordEndLine(allocator, upper, next_token)) {
            try buf.append('\n');
            prev_newline = true;
        }
    }

    return try buf.toOwnedSlice();
}

fn isSqlKeyword(s: []const u8) bool {
    const keywords = &[_][]const u8{
        "SELECT", "FROM", "WHERE", "INSERT", "INTO", "VALUES", "UPDATE", "SET", "DELETE",
        "JOIN", "LEFT", "RIGHT", "INNER", "OUTER", "ON", "GROUP", "BY", "ORDER", "HAVING",
        "LIMIT", "OFFSET", "AND", "OR", "NOT", "IN", "EXISTS", "UNION", "ALL", "DISTINCT",
        "CREATE", "TABLE", "DROP", "ALTER", "INDEX", "VIEW", "AS", "WITH", "CASE", "WHEN",
        "THEN", "ELSE", "END", "IF", "NULL", "TRUE", "FALSE",
    };
    for (keywords) |kw| {
        if (std.mem.eql(u8, s, kw)) return true;
    }
    return false;
}

fn isKeywordStart(s: []const u8) bool {
    const starts = &[_][]const u8{
        "SELECT", "FROM", "WHERE", "INSERT", "UPDATE", "DELETE", "JOIN",
        "GROUP", "ORDER", "HAVING", "LIMIT", "UNION", "CREATE", "DROP", "ALTER", "WITH",
    };
    for (starts) |kw| {
        if (std.mem.eql(u8, s, kw)) return true;
    }
    return false;
}

fn isKeywordEndLine(allocator: std.mem.Allocator, s: []const u8, next: ?[]const u8) !bool {
    if (std.mem.eql(u8, s, "FROM") or std.mem.eql(u8, s, "WHERE") or std.mem.eql(u8, s, "SET") or std.mem.eql(u8, s, "VALUES")) return true;
    if (next) |n| {
        const upper = try std.ascii.allocUpperString(allocator, n);
        defer allocator.free(upper);
        if (isKeywordStart(upper)) return true;
    }
    return false;
}

fn writeIndent(buf: *std.array_list.AlignedManaged(u8, null), n: usize) !void {
    var i: usize = 0;
    while (i < n) : (i += 1) {
        try buf.appendSlice("    ");
    }
}

// ============================================================
// SQL tool tests
// ============================================================

test "sql format select" {
    const allocator = std.testing.allocator;
    const input = "SELECT id,name FROM users WHERE age > 18;";
    const out = try formatSql(allocator, input);
    defer allocator.free(out);
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "SELECT"));
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "FROM"));
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "WHERE"));
}

test "sql format insert" {
    const allocator = std.testing.allocator;
    const input = "INSERT INTO users (id,name) VALUES (1,'Alice');";
    const out = try formatSql(allocator, input);
    defer allocator.free(out);
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "INSERT"));
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "VALUES"));
}
