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

var gpa = std.heap.GeneralPurposeAllocator(.{}){};
const allocator = gpa.allocator();

fn sendJson(req: ?*c.evhttp_request, code: c_int, body: []const u8) void {
    const out = c.evhttp_request_get_output_buffer(req);
    _ = c.evbuffer_add(out, body.ptr, body.len);
    _ = c.evhttp_add_header(c.evhttp_request_get_output_headers(req), "Content-Type", "application/json");
    c.evhttp_send_reply(req, code, null, out);
}

fn sendError(req: ?*c.evhttp_request, code: c_int, msg: []const u8) void {
    const fmt = "{{\"error\":\"{s}\"}}";
    const body = std.fmt.allocPrint(allocator, fmt, .{msg}) catch {
        c.evhttp_send_reply(req, code, msg, null);
        return;
    };
    defer allocator.free(body);
    sendJson(req, code, body);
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

    const valid = oschina_tools.validateCrontab(body);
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

    const query = if (parsed.value.object.get("query")) |v| v.string else {
        sendError(req, 400, "missing query");
        return;
    };
    const data = if (parsed.value.object.get("data")) |v| v.string else {
        sendError(req, 400, "missing data");
        return;
    };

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

    const input = if (parsed.value.object.get("input")) |v| v.string else {
        sendError(req, 400, "missing input");
        return;
    };
    const grammar = if (parsed.value.object.get("grammar")) |v| v.string else {
        sendError(req, 400, "missing grammar");
        return;
    };

    const parser = peg.tag(grammar);
    const result = parser(input) catch {
        sendJson(req, 200, "{\"matched\":false}");
        return;
    };

    const resp = std.fmt.allocPrint(allocator, "{{\"matched\":true,\"rest\":\"{s}\"}}", .{result.rest}) catch {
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

pub fn main() !void {
    const args = try std.process.argsAlloc(allocator);
    defer std.process.argsFree(allocator, args);

    var port: u16 = 8080;
    if (args.len > 2 and std.mem.eql(u8, args[1], "-p")) {
        port = try std.fmt.parseInt(u16, args[2], 10);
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
