const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // PEG library module
    const peg_mod = b.createModule(.{
        .root_source_file = b.path("src/peg.zig"),
        .target = target,
        .optimize = optimize,
    });

    // Library unit tests
    const lib_tests = b.addTest(.{
        .name = "peg-test",
        .root_module = peg_mod,
    });
    const run_lib_tests = b.addRunArtifact(lib_tests);
    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_lib_tests.step);

    // CLI tests
    const cli_test_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    cli_test_mod.addImport("peg", peg_mod);
    const cli_tests = b.addTest(.{
        .name = "peg-cli-test",
        .root_module = cli_test_mod,
    });
    const run_cli_tests = b.addRunArtifact(cli_tests);
    test_step.dependOn(&run_cli_tests.step);

    // Server tests
    const server_test_mod = b.createModule(.{
        .root_source_file = b.path("src/server_main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    server_test_mod.addImport("peg", peg_mod);
    server_test_mod.linkSystemLibrary("nng", .{});
    server_test_mod.addSystemIncludePath(.{ .cwd_relative = "/usr/local/include" });
    server_test_mod.addLibraryPath(.{ .cwd_relative = "/usr/local/lib" });
    const server_tests = b.addTest(.{
        .name = "peg-server-test",
        .root_module = server_test_mod,
    });
    const run_server_tests = b.addRunArtifact(server_tests);
    test_step.dependOn(&run_server_tests.step);

    // JSON tool tests
    const json_tool_test_mod = b.createModule(.{
        .root_source_file = b.path("src/json_tool.zig"),
        .target = target,
        .optimize = optimize,
    });
    json_tool_test_mod.addImport("peg", peg_mod);
    const json_tool_tests = b.addTest(.{
        .name = "peg-json-tool-test",
        .root_module = json_tool_test_mod,
    });
    const run_json_tool_tests = b.addRunArtifact(json_tool_tests);
    test_step.dependOn(&run_json_tool_tests.step);

    // SQL tool tests
    const sql_tool_test_mod = b.createModule(.{
        .root_source_file = b.path("src/sql_tool.zig"),
        .target = target,
        .optimize = optimize,
    });
    const sql_tool_tests = b.addTest(.{
        .name = "peg-sql-tool-test",
        .root_module = sql_tool_test_mod,
    });
    const run_sql_tool_tests = b.addRunArtifact(sql_tool_tests);
    test_step.dependOn(&run_sql_tool_tests.step);

    // oschina tools tests
    const oschina_tools_test_mod = b.createModule(.{
        .root_source_file = b.path("src/oschina_tools.zig"),
        .target = target,
        .optimize = optimize,
    });
    oschina_tools_test_mod.addImport("peg", peg_mod);
    const oschina_tools_tests = b.addTest(.{
        .name = "peg-oschina-tools-test",
        .root_module = oschina_tools_test_mod,
    });
    const run_oschina_tools_tests = b.addRunArtifact(oschina_tools_tests);
    test_step.dependOn(&run_oschina_tools_tests.step);

    // DSL tool tests
    const dsl_tool_test_mod = b.createModule(.{
        .root_source_file = b.path("src/dsl_tool.zig"),
        .target = target,
        .optimize = optimize,
    });
    dsl_tool_test_mod.addImport("peg", peg_mod);
    const dsl_tool_tests = b.addTest(.{
        .name = "peg-dsl-tool-test",
        .root_module = dsl_tool_test_mod,
    });
    const run_dsl_tool_tests = b.addRunArtifact(dsl_tool_tests);
    test_step.dependOn(&run_dsl_tool_tests.step);

    // CLI executable
    const cli_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    cli_mod.addImport("peg", peg_mod);

    const cli_exe = b.addExecutable(.{
        .name = "peg",
        .root_module = cli_mod,
    });
    b.installArtifact(cli_exe);

    // Server executable (links NNG)
    const server_mod = b.createModule(.{
        .root_source_file = b.path("src/server_main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    server_mod.addImport("peg", peg_mod);
    server_mod.linkSystemLibrary("nng", .{});
    server_mod.addSystemIncludePath(.{ .cwd_relative = "/usr/local/include" });
    server_mod.addLibraryPath(.{ .cwd_relative = "/usr/local/lib" });

    const server_exe = b.addExecutable(.{
        .name = "peg-server",
        .root_module = server_mod,
    });
    b.installArtifact(server_exe);

    // WASM module
    const wasm_target = b.resolveTargetQuery(.{
        .cpu_arch = .wasm32,
        .os_tag = .freestanding,
    });
    const wasm_mod = b.createModule(.{
        .root_source_file = b.path("src/wasm.zig"),
        .target = wasm_target,
        .optimize = optimize,
    });
    wasm_mod.addImport("peg", peg_mod);
    const wasm_json_tool_mod = b.createModule(.{
        .root_source_file = b.path("src/json_tool.zig"),
        .target = wasm_target,
        .optimize = optimize,
    });
    wasm_json_tool_mod.addImport("peg", peg_mod);
    wasm_mod.addImport("json_tool", wasm_json_tool_mod);
    const wasm_sql_tool_mod = b.createModule(.{
        .root_source_file = b.path("src/sql_tool.zig"),
        .target = wasm_target,
        .optimize = optimize,
    });
    wasm_mod.addImport("sql_tool", wasm_sql_tool_mod);
    const wasm_oschina_tools_mod = b.createModule(.{
        .root_source_file = b.path("src/oschina_tools.zig"),
        .target = wasm_target,
        .optimize = optimize,
    });
    wasm_oschina_tools_mod.addImport("peg", peg_mod);
    wasm_mod.addImport("oschina_tools", wasm_oschina_tools_mod);
    const wasm_dsl_tool_mod = b.createModule(.{
        .root_source_file = b.path("src/dsl_tool.zig"),
        .target = wasm_target,
        .optimize = optimize,
    });
    wasm_dsl_tool_mod.addImport("peg", peg_mod);
    wasm_mod.addImport("dsl_tool", wasm_dsl_tool_mod);

    const wasm_obj = b.addObject(.{
        .name = "peg-wasm",
        .root_module = wasm_mod,
    });
    wasm_obj.entry = .disabled;
    wasm_obj.rdynamic = true;
    b.getInstallStep().dependOn(&b.addInstallFile(wasm_obj.getEmittedBin(), "peg-wasm.wasm").step);

    // WASM build check (no test runner for freestanding wasm)
    const wasm_check = b.addExecutable(.{
        .name = "peg-wasm-check",
        .root_module = wasm_mod,
    });
    wasm_check.entry = .disabled;
    const wasm_check_step = b.step("wasm-check", "Check WASM module compiles");
    wasm_check_step.dependOn(&b.addInstallArtifact(wasm_check, .{}).step);

    // HTTP server executable (links libevent)
    const http_mod = b.createModule(.{
        .root_source_file = b.path("src/http_server.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    http_mod.addImport("peg", peg_mod);
    http_mod.linkSystemLibrary("event", .{});
    http_mod.addSystemIncludePath(.{ .cwd_relative = "/usr/local/include" });
    http_mod.addLibraryPath(.{ .cwd_relative = "/usr/local/lib" });

    const http_exe = b.addExecutable(.{
        .name = "peg-http",
        .root_module = http_mod,
    });
    b.installArtifact(http_exe);
}
