const std = @import("std");
const peg = @import("peg");
const json_tool = @import("json_tool.zig");
const sql_tool = @import("sql_tool.zig");
const oschina_tools = @import("oschina_tools.zig");
const dsl_tool = @import("dsl_tool.zig");

const c = @cImport({
    @cInclude("event2/event.h");
    @cInclude("event2/http.h");
    @cInclude("event2/buffer.h");
    @cInclude("event2/keyvalq_struct.h");
    @cInclude("signal.h");
    @cInclude("time.h");
});

const allocator = std.heap.page_allocator;

// ---------- 全局状态 ----------
var g_running: bool = true;
var g_request_count: std.atomic.Value(u64) = std.atomic.Value(u64).init(0);
var g_error_count: std.atomic.Value(u64) = std.atomic.Value(u64).init(0);
var g_start_time: i64 = 0;

// ---------- 工具函数 ----------

fn nowSec() i64 {
    return c.time(null);
}

fn sendJson(req: ?*c.evhttp_request, code: c_int, body: []const u8) void {
    const out = c.evhttp_request_get_output_buffer(req);
    _ = c.evbuffer_add(out, body.ptr, body.len);
    _ = c.evhttp_add_header(c.evhttp_request_get_output_headers(req), "Content-Type", "application/json");
    c.evhttp_send_reply(req, code, null, out);
}

fn sendError(req: ?*c.evhttp_request, code: c_int, msg: []const u8) void {
    _ = g_error_count.fetchAdd(1, .monotonic);
    var buf = std.array_list.AlignedManaged(u8, null).init(allocator);
    defer buf.deinit();
    buf.appendSlice("{\"error\":\"") catch {
        c.evhttp_send_reply(req, code, msg.ptr, null);
        return;
    };
    writeJsonStringContentTo(&buf, msg) catch {
        c.evhttp_send_reply(req, code, msg.ptr, null);
        return;
    };
    buf.appendSlice("\"}") catch {
        c.evhttp_send_reply(req, code, msg.ptr, null);
        return;
    };
    const body = buf.toOwnedSlice() catch {
        c.evhttp_send_reply(req, code, msg.ptr, null);
        return;
    };
    defer allocator.free(body);
    sendJson(req, code, body);
}

fn writeJsonStringContentTo(buf: *std.array_list.AlignedManaged(u8, null), s: []const u8) !void {
    for (s) |ch| {
        switch (ch) {
            '\\' => try buf.appendSlice("\\\\"),
            '"' => try buf.appendSlice("\\\""),
            '\n' => try buf.appendSlice("\\n"),
            '\r' => try buf.appendSlice("\\r"),
            '\t' => try buf.appendSlice("\\t"),
            else => {
                if (ch < 0x20) {
                    try buf.appendSlice("\\u00");
                    const hi: u8 = ch >> 4;
                    const lo: u8 = ch & 0x0f;
                    try buf.append(if (hi < 10) '0' + hi else 'a' + (hi - 10));
                    try buf.append(if (lo < 10) '0' + lo else 'a' + (lo - 10));
                } else {
                    try buf.append(ch);
                }
            },
        }
    }
}

fn writeJsonStringTo(buf: *std.array_list.AlignedManaged(u8, null), s: []const u8) !void {
    try buf.append('"');
    try writeJsonStringContentTo(buf, s);
    try buf.append('"');
}

fn readBody(req: ?*c.evhttp_request) ![]const u8 {
    const buf = c.evhttp_request_get_input_buffer(req);
    const len = c.evbuffer_get_length(buf);
    if (len == 0) return "";
    const data = try allocator.alloc(u8, len);
    errdefer allocator.free(data);
    const n = c.evbuffer_remove(buf, data.ptr, len);
    if (n < 0) {
        allocator.free(data);
        return error.ReadFailed;
    }
    return data[0..@intCast(n)];
}

fn addCorsHeaders(req: ?*c.evhttp_request) void {
    const headers = c.evhttp_request_get_output_headers(req);
    _ = c.evhttp_add_header(headers, "Access-Control-Allow-Origin", "*");
    _ = c.evhttp_add_header(headers, "Access-Control-Allow-Methods", "GET, POST, OPTIONS");
    _ = c.evhttp_add_header(headers, "Access-Control-Allow-Headers", "Content-Type");
}

fn logRequest(req: ?*c.evhttp_request, uri: []const u8, status: c_int, elapsed_sec: i64) void {
    const method = if (c.evhttp_request_get_command(req) == c.EVHTTP_REQ_POST) "POST" else "GET";
    std.log.info("{s} {s} {d} {d}s", .{ method, uri, status, elapsed_sec });
}

// ---------- 路由处理 ----------

fn routeJsonPrettify(req: ?*c.evhttp_request) void {
    addCorsHeaders(req);
    const body = readBody(req) catch {
        sendError(req, 400, "read body failed");
        return;
    };
    defer if (body.len > 0) allocator.free(body);

    const result = json_tool.prettify(allocator, body) catch {
        sendError(req, 400, "invalid json");
        return;
    };
    defer allocator.free(result);
    sendJson(req, 200, result);
}

fn routeJsonMinify(req: ?*c.evhttp_request) void {
    addCorsHeaders(req);
    const body = readBody(req) catch {
        sendError(req, 400, "read body failed");
        return;
    };
    defer if (body.len > 0) allocator.free(body);

    const result = json_tool.minify(allocator, body) catch {
        sendError(req, 400, "invalid json");
        return;
    };
    defer allocator.free(result);
    sendJson(req, 200, result);
}

fn routeJsonToCsv(req: ?*c.evhttp_request) void {
    addCorsHeaders(req);
    const body = readBody(req) catch {
        sendError(req, 400, "read body failed");
        return;
    };
    defer if (body.len > 0) allocator.free(body);

    const result = json_tool.toCsv(allocator, body) catch {
        sendError(req, 400, "invalid json");
        return;
    };
    defer allocator.free(result);
    _ = c.evhttp_add_header(c.evhttp_request_get_output_headers(req), "Content-Type", "text/csv");
    const out = c.evhttp_request_get_output_buffer(req);
    _ = c.evbuffer_add(out, result.ptr, result.len);
    c.evhttp_send_reply(req, 200, null, out);
}

fn routeSqlFormat(req: ?*c.evhttp_request) void {
    addCorsHeaders(req);
    const body = readBody(req) catch {
        sendError(req, 400, "read body failed");
        return;
    };
    defer if (body.len > 0) allocator.free(body);

    const result = sql_tool.formatSql(allocator, body) catch {
        sendError(req, 400, "format failed");
        return;
    };
    defer allocator.free(result);
    _ = c.evhttp_add_header(c.evhttp_request_get_output_headers(req), "Content-Type", "text/plain");
    const out = c.evhttp_request_get_output_buffer(req);
    _ = c.evbuffer_add(out, result.ptr, result.len);
    c.evhttp_send_reply(req, 200, null, out);
}

fn routeValidateUuid(req: ?*c.evhttp_request) void {
    addCorsHeaders(req);
    const body = readBody(req) catch {
        sendError(req, 400, "read body failed");
        return;
    };
    defer if (body.len > 0) allocator.free(body);

    const valid = oschina_tools.validateUuid(body);
    const resp = if (valid) "{\"valid\":true}" else "{\"valid\":false}";
    sendJson(req, 200, resp);
}

fn routeValidateCrontab(req: ?*c.evhttp_request) void {
    addCorsHeaders(req);
    const body = readBody(req) catch {
        sendError(req, 400, "read body failed");
        return;
    };
    defer if (body.len > 0) allocator.free(body);

    const valid = oschina_tools.validateCron(body);
    const resp = if (valid) "{\"valid\":true}" else "{\"valid\":false}";
    sendJson(req, 200, resp);
}

fn routeValidateUrl(req: ?*c.evhttp_request) void {
    addCorsHeaders(req);
    const body = readBody(req) catch {
        sendError(req, 400, "read body failed");
        return;
    };
    defer if (body.len > 0) allocator.free(body);

    const valid = oschina_tools.validateUrl(body);
    const resp = if (valid) "{\"valid\":true}" else "{\"valid\":false}";
    sendJson(req, 200, resp);
}

fn routeDslQuery(req: ?*c.evhttp_request) void {
    addCorsHeaders(req);
    const body = readBody(req) catch {
        sendError(req, 400, "read body failed");
        return;
    };
    defer if (body.len > 0) allocator.free(body);

    const parsed = std.json.parseFromSlice(std.json.Value, allocator, body, .{}) catch {
        sendError(req, 400, "invalid json");
        return;
    };
    defer parsed.deinit();

    const query_val = parsed.value.object.get("query") orelse {
        sendError(req, 400, "missing query");
        return;
    };
    if (query_val != .string) {
        sendError(req, 400, "query must be string");
        return;
    }
    const query = query_val.string;

    const data_val = parsed.value.object.get("data") orelse {
        sendError(req, 400, "missing data");
        return;
    };
    if (data_val != .string) {
        sendError(req, 400, "data must be string");
        return;
    }
    const data = data_val.string;

    const result = dsl_tool.execute(allocator, query, data) catch {
        sendError(req, 400, "dsl execution failed");
        return;
    };
    defer allocator.free(result);
    sendJson(req, 200, result);
}

fn routePegParse(req: ?*c.evhttp_request) void {
    addCorsHeaders(req);
    const body = readBody(req) catch {
        sendError(req, 400, "read body failed");
        return;
    };
    defer if (body.len > 0) allocator.free(body);

    const parsed = std.json.parseFromSlice(std.json.Value, allocator, body, .{}) catch {
        sendError(req, 400, "invalid json");
        return;
    };
    defer parsed.deinit();

    const input_val = parsed.value.object.get("input") orelse {
        sendError(req, 400, "missing input");
        return;
    };
    if (input_val != .string) {
        sendError(req, 400, "input must be string");
        return;
    }
    const input = input_val.string;

    const grammar_val = parsed.value.object.get("grammar") orelse {
        sendError(req, 400, "missing grammar");
        return;
    };
    if (grammar_val != .string) {
        sendError(req, 400, "grammar must be string");
        return;
    }
    const grammar = grammar_val.string;

    if (!std.mem.startsWith(u8, input, grammar)) {
        sendJson(req, 200, "{\"matched\":false}");
        return;
    }

    var resp_buf = std.array_list.AlignedManaged(u8, null).init(allocator);
    defer resp_buf.deinit();
    resp_buf.appendSlice("{\"matched\":true,\"rest\":") catch {
        sendError(req, 500, "internal error");
        return;
    };
    writeJsonStringTo(&resp_buf, input[grammar.len..]) catch {
        sendError(req, 500, "internal error");
        return;
    };
    resp_buf.append('}') catch {
        sendError(req, 500, "internal error");
        return;
    };
    const resp = resp_buf.toOwnedSlice() catch {
        sendError(req, 500, "internal error");
        return;
    };
    defer allocator.free(resp);
    sendJson(req, 200, resp);
}

fn routeHealth(req: ?*c.evhttp_request) void {
    addCorsHeaders(req);
    sendJson(req, 200, "{\"status\":\"ok\"}");
}

fn routeMetrics(req: ?*c.evhttp_request) void {
    addCorsHeaders(req);
    const reqs = g_request_count.load(.monotonic);
    const errs = g_error_count.load(.monotonic);
    const uptime_sec = nowSec() - g_start_time;
    const resp = std.fmt.allocPrint(allocator, "{{\"requests\":{d},\"errors\":{d},\"uptime_sec\":{d}}}", .{ reqs, errs, uptime_sec }) catch {
        sendError(req, 500, "internal error");
        return;
    };
    defer allocator.free(resp);
    sendJson(req, 200, resp);
}

fn routeOptions(req: ?*c.evhttp_request) void {
    addCorsHeaders(req);
    c.evhttp_send_reply(req, 204, null, null);
}

// ---------- 请求处理器 ----------

export fn requestHandler(req: ?*c.evhttp_request, arg: ?*anyopaque) void {
    _ = arg;
    const t0 = nowSec();
    _ = g_request_count.fetchAdd(1, .monotonic);

    const uri_ptr = c.evhttp_request_get_uri(req);
    const uri = std.mem.span(uri_ptr);
    const method = c.evhttp_request_get_command(req);

    if (method == c.EVHTTP_REQ_OPTIONS) {
        routeOptions(req);
        logRequest(req, uri, 204, nowSec() - t0);
        return;
    }

    if (method != c.EVHTTP_REQ_POST and !std.mem.eql(u8, uri, "/health") and !std.mem.eql(u8, uri, "/metrics")) {
        sendError(req, 405, "method not allowed");
        logRequest(req, uri, 405, nowSec() - t0);
        return;
    }

    if (std.mem.eql(u8, uri, "/api/json/prettify")) {
        routeJsonPrettify(req);
    } else if (std.mem.eql(u8, uri, "/api/json/minify")) {
        routeJsonMinify(req);
    } else if (std.mem.eql(u8, uri, "/api/json/to-csv")) {
        routeJsonToCsv(req);
    } else if (std.mem.eql(u8, uri, "/api/sql/format")) {
        routeSqlFormat(req);
    } else if (std.mem.eql(u8, uri, "/api/validate/uuid")) {
        routeValidateUuid(req);
    } else if (std.mem.eql(u8, uri, "/api/validate/crontab")) {
        routeValidateCrontab(req);
    } else if (std.mem.eql(u8, uri, "/api/validate/url")) {
        routeValidateUrl(req);
    } else if (std.mem.eql(u8, uri, "/api/dsl/query")) {
        routeDslQuery(req);
    } else if (std.mem.eql(u8, uri, "/api/peg/parse")) {
        routePegParse(req);
    } else if (std.mem.eql(u8, uri, "/health")) {
        routeHealth(req);
    } else if (std.mem.eql(u8, uri, "/metrics")) {
        routeMetrics(req);
    } else {
        sendError(req, 404, "not found");
        logRequest(req, uri, 404, nowSec() - t0);
        return;
    }

    logRequest(req, uri, 200, nowSec() - t0);
}

// ---------- 信号处理：优雅关闭 ----------

export fn signalHandler(sig: c_int, events: c_short, arg: ?*anyopaque) void {
    _ = sig;
    _ = events;
    _ = arg;
    g_running = false;
    std.log.info("received signal, shutting down...", .{});
}

// ---------- main ----------

pub fn main(init: std.process.Init) !void {
    const args = init.minimal.args.vector;

    var port: u16 = 8080;
    var bind_addr: []const u8 = "0.0.0.0";
    if (args.len > 2 and std.mem.eql(u8, std.mem.sliceTo(args[1], 0), "-p")) {
        port = try std.fmt.parseInt(u16, std.mem.sliceTo(args[2], 0), 10);
    }
    if (args.len > 4 and std.mem.eql(u8, std.mem.sliceTo(args[3], 0), "-b")) {
        bind_addr = std.mem.sliceTo(args[4], 0);
    }

    g_start_time = nowSec();

    const base = c.event_base_new();
    if (base == null) {
        std.log.err("failed to create event base", .{});
        return error.EventBaseFailed;
    }
    defer c.event_base_free(base);

    const http = c.evhttp_new(base);
    if (http == null) {
        std.log.err("failed to create evhttp", .{});
        return error.EvhttpFailed;
    }
    defer c.evhttp_free(http);

    // 安全限制
    c.evhttp_set_max_body_size(http, 10 * 1024 * 1024); // 10MB max body
    c.evhttp_set_max_headers_size(http, 64 * 1024); // 64KB max headers
    c.evhttp_set_timeout(http, 30); // 30s timeout

    c.evhttp_set_gencb(http, requestHandler, null);

    const handle = c.evhttp_bind_socket_with_handle(http, bind_addr.ptr, port);
    if (handle == null) {
        std.log.err("failed to bind to {s}:{d}", .{ bind_addr, port });
        return error.BindFailed;
    }

    // 信号处理
    const sigint = c.evsignal_new(base, c.SIGINT, signalHandler, null);
    defer c.event_free(sigint);
    _ = c.event_add(sigint, null);

    const sigterm = c.evsignal_new(base, c.SIGTERM, signalHandler, null);
    defer c.event_free(sigterm);
    _ = c.event_add(sigterm, null);

    std.log.info("peg-http server listening on {s}:{d}", .{ bind_addr, port });

    while (g_running) {
        _ = c.event_base_loop(base, c.EVLOOP_ONCE);
    }

    std.log.info("server stopped. total requests: {d}, errors: {d}", .{
        g_request_count.load(.monotonic),
        g_error_count.load(.monotonic),
    });
}

test "http server imports" {
    _ = peg;
    _ = json_tool;
    _ = sql_tool;
    _ = oschina_tools;
    _ = dsl_tool;
}
