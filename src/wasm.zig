const std = @import("std");
const peg = @import("peg");
const json_tool = @import("json_tool.zig");
const sql_tool = @import("sql_tool.zig");
const oschina_tools = @import("oschina_tools.zig");
const dsl_tool = @import("dsl_tool.zig");

// Simple bump allocator for WASM
var wasm_memory: [1024 * 1024]u8 = undefined; // 1MB preallocated
var wasm_fba = std.heap.FixedBufferAllocator.init(&wasm_memory);
const allocator = wasm_fba.allocator();

/// Export memory for JS host
export var memory: [1024 * 1024]u8 = undefined;

/// Allocate memory from the fixed buffer (returns pointer)
export fn wasmAlloc(size: usize) usize {
    const ptr = allocator.alloc(u8, size) catch return 0;
    return @intFromPtr(ptr.ptr);
}

/// Free memory (no-op for fixed buffer, but provided for API consistency)
export fn wasmFree(ptr: usize, size: usize) void {
    const p: [*]u8 = @ptrFromInt(ptr);
    allocator.free(p[0..size]);
}

/// Reset the allocator (call between requests to reclaim memory)
export fn wasmReset() void {
    wasm_fba.reset();
}

/// Simple runtime tag match: returns 0 on success, 1 on error
export fn pegTag(input_ptr: usize, input_len: usize, tag_ptr: usize, tag_len: usize) u32 {
    const input = @as([*]const u8, @ptrFromInt(input_ptr))[0..input_len];
    const tag_str = @as([*]const u8, @ptrFromInt(tag_ptr))[0..tag_len];
    if (input.len < tag_str.len) return 1;
    if (!std.mem.eql(u8, input[0..tag_str.len], tag_str)) return 1;
    return 0;
}

/// Pretty-print JSON: returns output pointer (or 0 on error), writes len to out_len_ptr
export fn jsonPrettify(input_ptr: usize, input_len: usize, out_len_ptr: usize) usize {
    const input = @as([*]const u8, @ptrFromInt(input_ptr))[0..input_len];
    const result = json_tool.prettify(allocator, input) catch return 0;
    const out_len = @as(*usize, @ptrFromInt(out_len_ptr));
    out_len.* = result.len;
    return @intFromPtr(result.ptr);
}

/// Minify JSON: returns output pointer (or 0 on error), writes len to out_len_ptr
export fn jsonMinify(input_ptr: usize, input_len: usize, out_len_ptr: usize) usize {
    const input = @as([*]const u8, @ptrFromInt(input_ptr))[0..input_len];
    const result = json_tool.minify(allocator, input) catch return 0;
    const out_len = @as(*usize, @ptrFromInt(out_len_ptr));
    out_len.* = result.len;
    return @intFromPtr(result.ptr);
}

/// JSON to CSV: returns output pointer (or 0 on error), writes len to out_len_ptr
export fn jsonToCsv(input_ptr: usize, input_len: usize, out_len_ptr: usize) usize {
    const input = @as([*]const u8, @ptrFromInt(input_ptr))[0..input_len];
    const result = json_tool.toCsv(allocator, input) catch return 0;
    const out_len = @as(*usize, @ptrFromInt(out_len_ptr));
    out_len.* = result.len;
    return @intFromPtr(result.ptr);
}

/// Format SQL: returns output pointer (or 0 on error), writes len to out_len_ptr
export fn sqlFormat(input_ptr: usize, input_len: usize, out_len_ptr: usize) usize {
    const input = @as([*]const u8, @ptrFromInt(input_ptr))[0..input_len];
    const result = sql_tool.formatSql(allocator, input) catch return 0;
    const out_len = @as(*usize, @ptrFromInt(out_len_ptr));
    out_len.* = result.len;
    return @intFromPtr(result.ptr);
}

/// Validate UUID: returns 1 if valid, 0 if invalid
export fn validateUuid(input_ptr: usize, input_len: usize) u32 {
    const input = @as([*]const u8, @ptrFromInt(input_ptr))[0..input_len];
    return if (oschina_tools.validateUuid(input)) 1 else 0;
}

/// Validate crontab: returns 1 if valid, 0 if invalid
export fn validateCrontab(input_ptr: usize, input_len: usize) u32 {
    const input = @as([*]const u8, @ptrFromInt(input_ptr))[0..input_len];
    return if (oschina_tools.validateCron(input)) 1 else 0;
}

/// Validate URL: returns 1 if valid, 0 if invalid
export fn validateUrl(input_ptr: usize, input_len: usize) u32 {
    const input = @as([*]const u8, @ptrFromInt(input_ptr))[0..input_len];
    return if (oschina_tools.validateUrl(input)) 1 else 0;
}

/// Execute DSL query: returns output pointer (or 0 on error), writes len to out_len_ptr
export fn dslQuery(query_ptr: usize, query_len: usize, json_ptr: usize, json_len: usize, out_len_ptr: usize) usize {
    const query = @as([*]const u8, @ptrFromInt(query_ptr))[0..query_len];
    const json_input = @as([*]const u8, @ptrFromInt(json_ptr))[0..json_len];
    const result = dsl_tool.execute(allocator, query, json_input) catch return 0;
    const out_len = @as(*usize, @ptrFromInt(out_len_ptr));
    out_len.* = result.len;
    return @intFromPtr(result.ptr);
}
