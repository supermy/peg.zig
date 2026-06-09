const std = @import("std");
const json = std.json;
const peg = @import("peg");

pub const DslError = error{
    InvalidQuery,
    InvalidJson,
};

/// Simple DSL: "SELECT field1,field2 WHERE age > 20"
/// Operates on JSON array of objects
pub fn execute(allocator: std.mem.Allocator, query: []const u8, json_input: []const u8) ![]const u8 {
    const parsed = try json.parseFromSlice(json.Value, allocator, json_input, .{});
    defer parsed.deinit();

    if (parsed.value != .array) return DslError.InvalidJson;

    // Use arena for all intermediate allocations; only result string uses main allocator
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const aa = arena.allocator();

    // Parse query
    const q = try parseQuery(aa, query);

    // Filter and project
    var result = std.array_list.AlignedManaged(json.Value, null).init(aa);
    defer result.deinit();

    for (parsed.value.array.items) |item| {
        if (item != .object) continue;
        if (q.where_field) |wf| {
            if (!try matchWhere(item.object, wf, q.where_op, q.where_val)) continue;
        }
        var obj: json.ObjectMap = .empty;
        if (q.select_all) {
            var it = item.object.iterator();
            while (it.next()) |entry| {
                try obj.put(aa, try aa.dupe(u8, entry.key_ptr.*), try cloneValue(aa, entry.value_ptr.*));
            }
        } else {
            for (q.select_fields.items) |field| {
                if (item.object.get(field)) |val| {
                    try obj.put(aa, try aa.dupe(u8, field), try cloneValue(aa, val));
                }
            }
        }
        try result.append(json.Value{ .object = obj });
    }

    // Build result JSON array
    var buf = std.array_list.AlignedManaged(u8, null).init(allocator);
    defer buf.deinit();
    try buf.append('[');
    for (result.items, 0..) |item, i| {
        if (i > 0) try buf.append(',');
        try stringifyValue(item, &buf);
    }
    try buf.append(']');
    return try buf.toOwnedSlice();
}

const Query = struct {
    select_all: bool,
    select_fields: std.ArrayListUnmanaged([]const u8),
    where_field: ?[]const u8,
    where_op: []const u8,
    where_val: []const u8,

    fn deinit(self: *Query, allocator: std.mem.Allocator) void {
        for (self.select_fields.items) |f| allocator.free(f);
        self.select_fields.deinit(allocator);
        if (self.where_field) |f| allocator.free(f);
        allocator.free(self.where_op);
        allocator.free(self.where_val);
    }
};

fn parseQuery(allocator: std.mem.Allocator, query: []const u8) !Query {
    var q = Query{
        .select_all = false,
        .select_fields = .empty,
        .where_field = null,
        .where_op = &[_]u8{},
        .where_val = &[_]u8{},
    };
    errdefer q.deinit(allocator);

    var rest = std.mem.trim(u8, query, " ");

    // Expect SELECT
    if (!std.mem.startsWith(u8, rest, "SELECT ") and !std.mem.startsWith(u8, rest, "select ")) return DslError.InvalidQuery;
    rest = rest[7..];

    // Parse fields until WHERE
    const where_idx = std.mem.indexOf(u8, rest, " WHERE ") orelse std.mem.indexOf(u8, rest, " where ");
    const fields_part = if (where_idx) |i| rest[0..i] else rest;
    rest = if (where_idx) |i| rest[i..] else "";

    if (std.mem.eql(u8, std.mem.trim(u8, fields_part, " "), "*")) {
        q.select_all = true;
    } else {
        var field_it = std.mem.splitScalar(u8, fields_part, ',');
        while (field_it.next()) |f| {
            const trimmed = std.mem.trim(u8, f, " ");
            if (trimmed.len == 0) continue;
            try q.select_fields.append(allocator, try allocator.dupe(u8, trimmed));
        }
    }

    // Parse WHERE
    if (rest.len > 0) {
        const where_prefix: usize = if (std.mem.startsWith(u8, rest, " WHERE ")) 7 else if (std.mem.startsWith(u8, rest, " where ")) 7 else return DslError.InvalidQuery;
        rest = std.mem.trim(u8, rest[where_prefix..], " ");

        // Parse field op value
        var tokens: std.ArrayListUnmanaged([]const u8) = .empty;

        var tok_it = std.mem.splitScalar(u8, rest, ' ');
        while (tok_it.next()) |t| {
            const trimmed = std.mem.trim(u8, t, " ");
            if (trimmed.len == 0) continue;
            try tokens.append(allocator, try allocator.dupe(u8, trimmed));
        }

        if (tokens.items.len < 3) {
            for (tokens.items) |t| allocator.free(t);
            tokens.deinit(allocator);
            return DslError.InvalidQuery;
        }
        q.where_field = tokens.items[0];
        q.where_op = tokens.items[1];
        q.where_val = tokens.items[2];
        for (tokens.items[3..]) |t| allocator.free(t);
        tokens.deinit(allocator);
    }

    return q;
}

fn matchWhere(obj: json.ObjectMap, field: []const u8, op: []const u8, val_str: []const u8) !bool {
    const val = obj.get(field) orelse return false;
    switch (val) {
        .integer => |i| {
            const cmp = std.fmt.parseInt(i64, val_str, 10) catch return false;
            if (std.mem.eql(u8, op, "=") or std.mem.eql(u8, op, "==")) return i == cmp;
            if (std.mem.eql(u8, op, "!=")) return i != cmp;
            if (std.mem.eql(u8, op, ">")) return i > cmp;
            if (std.mem.eql(u8, op, "<")) return i < cmp;
            if (std.mem.eql(u8, op, ">=")) return i >= cmp;
            if (std.mem.eql(u8, op, "<=")) return i <= cmp;
        },
        .float => |f| {
            const cmp = std.fmt.parseFloat(f64, val_str) catch return false;
            if (std.mem.eql(u8, op, "=") or std.mem.eql(u8, op, "==")) return f == cmp;
            if (std.mem.eql(u8, op, "!=")) return f != cmp;
            if (std.mem.eql(u8, op, ">")) return f > cmp;
            if (std.mem.eql(u8, op, "<")) return f < cmp;
            if (std.mem.eql(u8, op, ">=")) return f >= cmp;
            if (std.mem.eql(u8, op, "<=")) return f <= cmp;
        },
        .string => |s| {
            if (std.mem.eql(u8, op, "=") or std.mem.eql(u8, op, "==")) return std.mem.eql(u8, s, val_str);
            if (std.mem.eql(u8, op, "!=")) return !std.mem.eql(u8, s, val_str);
        },
        .bool => |b| {
            const cmp = std.mem.eql(u8, val_str, "true");
            if (std.mem.eql(u8, op, "=") or std.mem.eql(u8, op, "==")) return b == cmp;
            if (std.mem.eql(u8, op, "!=")) return b != cmp;
        },
        else => {},
    }
    return false;
}

fn cloneValue(allocator: std.mem.Allocator, val: json.Value) !json.Value {
    switch (val) {
        .null => return .null,
        .bool => |b| return json.Value{ .bool = b },
        .integer => |i| return json.Value{ .integer = i },
        .float => |f| return json.Value{ .float = f },
        .number_string => |s| return json.Value{ .number_string = try allocator.dupe(u8, s) },
        .string => |s| return json.Value{ .string = try allocator.dupe(u8, s) },
        .array => |arr| {
            var new_arr = json.Array.initCapacity(allocator, arr.items.len) catch return val;
            for (arr.items) |item| {
                new_arr.appendAssumeCapacity(try cloneValue(allocator, item));
            }
            return json.Value{ .array = new_arr };
        },
        .object => |obj| {
            var new_obj: json.ObjectMap = .empty;
            var it = obj.iterator();
            while (it.next()) |entry| {
                try new_obj.put(allocator, try allocator.dupe(u8, entry.key_ptr.*), try cloneValue(allocator, entry.value_ptr.*));
            }
            return json.Value{ .object = new_obj };
        },
    }
}

fn writeJsonStringContent(buf: *std.array_list.AlignedManaged(u8, null), s: []const u8) !void {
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
}

fn stringifyValue(val: json.Value, buf: *std.array_list.AlignedManaged(u8, null)) !void {
    switch (val) {
        .null => try buf.appendSlice("null"),
        .bool => |b| try buf.appendSlice(if (b) "true" else "false"),
        .integer => |i| try buf.print("{d}", .{i}),
        .float => |f| try buf.print("{d}", .{f}),
        .number_string => |s| try buf.appendSlice(s),
        .string => |s| {
            try buf.append('"');
            try writeJsonStringContent(buf, s);
            try buf.append('"');
        },
        .object => |obj| {
            try buf.append('{');
            var it = obj.iterator();
            var i: usize = 0;
            const len = obj.count();
            while (it.next()) |entry| {
                try buf.append('"');
                try writeJsonStringContent(buf, entry.key_ptr.*);
                try buf.appendSlice("\":");
                try stringifyValue(entry.value_ptr.*, buf);
                if (i < len - 1) try buf.append(',');
                i += 1;
            }
            try buf.append('}');
        },
        .array => |arr| {
            try buf.append('[');
            for (arr.items, 0..) |item, i| {
                try stringifyValue(item, buf);
                if (i < arr.items.len - 1) try buf.append(',');
            }
            try buf.append(']');
        },
    }
}

// ============================================================
// Tests
// ============================================================

test "dsl select all" {
    const allocator = std.testing.allocator;
    const query = "SELECT *";
    const input = "[{\"name\":\"Alice\",\"age\":30},{\"name\":\"Bob\",\"age\":25}]";
    const out = try execute(allocator, query, input);
    defer allocator.free(out);
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "Alice"));
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "Bob"));
}

test "dsl select fields" {
    const allocator = std.testing.allocator;
    const query = "SELECT name";
    const input = "[{\"name\":\"Alice\",\"age\":30}]";
    const out = try execute(allocator, query, input);
    defer allocator.free(out);
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "\"name\""));
    try std.testing.expect(!std.mem.containsAtLeast(u8, out, 1, "\"age\""));
}

test "dsl where integer" {
    const allocator = std.testing.allocator;
    const query = "SELECT name WHERE age > 25";
    const input = "[{\"name\":\"Alice\",\"age\":30},{\"name\":\"Bob\",\"age\":20}]";
    const out = try execute(allocator, query, input);
    defer allocator.free(out);
    try std.testing.expect(std.mem.containsAtLeast(u8, out, 1, "Alice"));
    try std.testing.expect(!std.mem.containsAtLeast(u8, out, 1, "Bob"));
}
