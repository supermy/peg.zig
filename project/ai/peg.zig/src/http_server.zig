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
});

const allocator = std.heap.page_allocator;

fn sendJson(req: ?*c.evhttp_request, code: c_int, body: []const u8) void {
    const out = c.evhttp_request_get_output_buffer(req);
    _ = c.evbuffer_add(out, body.ptr, body.len);
    _ = c.evhttp_add_header(c.evhttp_request_get_output_headers(req), "Content-Type", "application/json");
    c.evhttp_send_reply(req, code, null, out);
}

fn sendError(req: ?*c.evhttp_request, code: c_int, msg: []const u8) void {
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
    _ = c.evbuffer_remove(buf, data.ptr, len);
    return data;
}

fn routeJsonPrettify(req: ?*c.evhttp_request) void {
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
    const body = readBody(req) catch {
        sendError(req, 400, "read body failed");
        return;
    };
    defer if (body.len > 0) allocator.free(body);

    // Expect JSON: {"query":"...","data":"..."}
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

    // Runtime tag match (peg.tag requires comptime, so use std.mem.startsWith)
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
    sendJson(req, 200, "{\"status\":\"ok\"}");
}

export fn requestHandler(req: ?*c.evhttp_request, arg: ?*anyopaque) void {
    _ = arg;
    const uri_ptr = c.evhttp_request_get_uri(req);
    const uri = std.mem.span(uri_ptr);
    const method = c.evhttp_request_get_command(req);

    if (method != c.EVHTTP_REQ_POST and !std.mem.eql(u8, uri, "/health")) {
        sendError(req, 405, "method not allowed");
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
    } else {
        sendError(req, 404, "not found");
    }
}

pub fn main(init: std.process.Init) !void {
    const args = init.minimal.args.vector;

    var port: u16 = 8080;
    if (args.len > 2 and std.mem.eql(u8, std.mem.sliceTo(args[1], 0), "-p")) {
        port = try std.fmt.parseInt(u16, std.mem.sliceTo(args[2], 0), 10);
    }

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

    c.evhttp_set_gencb(http, requestHandler, null);

    const handle = c.evhttp_bind_socket_with_handle(http, "0.0.0.0", port);
    if (handle == null) {
        std.log.err("failed to bind to port {d}", .{port});
        return error.BindFailed;
    }

    std.log.info("peg-http server listening on 0.0.0.0:{d}", .{port});
    _ = c.event_base_dispatch(base);
}

test "http server imports" {
    // Smoke test: ensure module compiles
    _ = peg;
    _ = json_tool;
    _ = sql_tool;
    _ = oschina_tools;
    _ = dsl_tool;
}
