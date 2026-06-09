const std = @import("std");
const c = @cImport({
    @cInclude("stdio.h");
    @cInclude("stdlib.h");
});

fn readFileC(allocator: std.mem.Allocator, path: []const u8) ![]const u8 {
    const file = c.fopen(path.ptr, "r");
    if (file == null) return error.FileNotFound;
    defer _ = c.fclose(file);
    _ = c.fseek(file, 0, c.SEEK_END);
    const size = c.ftell(file);
    if (size < 0) return error.ReadFailed;
    _ = c.fseek(file, 0, c.SEEK_SET);
    const buf = try allocator.alloc(u8, @intCast(size));
    const read_size = c.fread(buf.ptr, 1, @intCast(size), file);
    if (read_size != @as(c_ulong, @intCast(size))) return error.ReadFailed;
    return buf;
}

/// Simple code review: checks for TODO, FIXME, unsafe, panic, etc.
pub fn reviewFile(allocator: std.mem.Allocator, path: []const u8) !void {
    const content = readFileC(allocator, path) catch |e| {
        std.debug.print("ERR Cannot read file: {s}\n", .{@errorName(e)});
        return;
    };
    defer allocator.free(content);

    var line_it = std.mem.splitScalar(u8, content, '\n');
    var line_no: usize = 0;
    var issues: usize = 0;

    while (line_it.next()) |line| {
        line_no += 1;
        if (std.mem.indexOf(u8, line, "TODO")) |_| {
            std.debug.print("[WARN] L{d}: TODO found\n", .{line_no});
            issues += 1;
        }
        if (std.mem.indexOf(u8, line, "FIXME")) |_| {
            std.debug.print("[WARN] L{d}: FIXME found\n", .{line_no});
            issues += 1;
        }
        if (std.mem.indexOf(u8, line, "unsafe")) |_| {
            std.debug.print("[WARN] L{d}: 'unsafe' usage\n", .{line_no});
            issues += 1;
        }
        if (std.mem.indexOf(u8, line, "panic(")) |_| {
            std.debug.print("[CRIT] L{d}: panic() usage - consider returning error\n", .{line_no});
            issues += 1;
        }
        if (std.mem.indexOf(u8, line, "catch unreachable")) |_| {
            std.debug.print("[CRIT] L{d}: catch unreachable - dangerous\n", .{line_no});
            issues += 1;
        }
        if (std.mem.indexOf(u8, line, "// HACK")) |_| {
            std.debug.print("[WARN] L{d}: HACK comment\n", .{line_no});
            issues += 1;
        }
    }

    if (issues == 0) {
        std.debug.print("OK No obvious issues found in {s}\n", .{path});
    } else {
        std.debug.print("Found {d} issue(s) in {s}\n", .{ issues, path });
    }
}

/// Simple refactoring suggestions
pub fn suggestRefactor(allocator: std.mem.Allocator, path: []const u8) !void {
    const content = readFileC(allocator, path) catch |e| {
        std.debug.print("ERR Cannot read file: {s}\n", .{@errorName(e)});
        return;
    };
    defer allocator.free(content);

    var line_it = std.mem.splitScalar(u8, content, '\n');
    var line_no: usize = 0;
    var suggestions: usize = 0;

    while (line_it.next()) |line| {
        line_no += 1;
        if (std.mem.indexOf(u8, line, "std.debug.print")) |_| {
            std.debug.print("[SUGGEST] L{d}: Consider using a proper logger instead of std.debug.print\n", .{line_no});
            suggestions += 1;
        }
        if (std.mem.indexOf(u8, line, "var it =")) |_| {
            std.debug.print("[SUGGEST] L{d}: Consider more descriptive variable names than 'it'\n", .{line_no});
            suggestions += 1;
        }
        if (std.mem.indexOf(u8, line, "// TODO")) |_| {
            std.debug.print("[SUGGEST] L{d}: TODO should be tracked in issue tracker\n", .{line_no});
            suggestions += 1;
        }
        if (line.len > 120) {
            std.debug.print("[SUGGEST] L{d}: Line too long ({d} chars), consider breaking\n", .{ line_no, line.len });
            suggestions += 1;
        }
    }

    if (suggestions == 0) {
        std.debug.print("OK No refactoring suggestions for {s}\n", .{path});
    } else {
        std.debug.print("Found {d} suggestion(s) for {s}\n", .{ suggestions, path });
    }
}

/// Run TDD: execute zig build test via system()
pub fn runTdd() !void {
    std.debug.print("Running TDD (zig build test)...\n", .{});
    const code = c.system("zig build test");
    if (code == 0) {
        std.debug.print("TDD PASSED (exit code 0)\n", .{});
    } else {
        std.debug.print("TDD FAILED (exit code {d})\n", .{code});
    }
}
