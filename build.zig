const std = @import("std");

/// What a project that depends on ladar builds: the `ladar` module, which imports aegis alone.
/// The tests, checks and gate are `dev`'s.
pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    _ = ladarModule(b, b, target, optimize);
}

fn ladarModule(b: *std.Build, p: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Module {
    const module = b.addModule("ladar", .{ .root_source_file = p.path("src/cpu.zig"), .target = target, .optimize = optimize });
    module.addImport("aegis", p.dependency("aegis", .{ .target = target, .optimize = optimize }).module("aegis"));
    return module;
}

/// The tests' root, with shakedown from the development graph alone.
fn testModule(b: *std.Build, p: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = p.path("src/cpu.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "aegis", .module = p.dependency("aegis", .{ .target = target, .optimize = optimize }).module("aegis") },
            .{ .name = "shakedown", .module = b.dependency("shakedown", .{ .target = target, .optimize = optimize }).module("shakedown") },
        },
    });
}

/// ladar's development: its tests and checks under preflight's gate. Run through bay.
pub fn dev(b: *std.Build, tools: type) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const test_filter = b.option([]const u8, "test-filter", "Select tests by name");
    const package = b.dependency("ladar", .{ .target = target, .optimize = optimize });
    const p = package.builder;
    const filters = if (test_filter) |filter| &.{filter} else &.{};
    const tests = b.addTest(.{ .name = "ladar-tests", .filters = filters, .root_module = testModule(b, p, target, optimize) });
    const check = b.step("check", "Compile the tests without running them");
    const test_step = b.step("test", "Run the tests");
    test_step.dependOn(&b.addRunArtifact(tests).step);
    check.dependOn(&tests.step);
    // On Linux libc holds the auxiliary vector of a program that links it, and std's start code
    // that of one that does not, so the tests of that word run both ways. They are a root of
    // their own, without the property: Zig's fuzzer takes a fuzz test from one binary alone.
    if (target.result.os.tag == .linux) {
        const with_libc = b.addTest(.{
            .name = "ladar-libc-tests",
            .filters = filters,
            .root_module = b.createModule(.{ .root_source_file = p.path("src/hwcap_test.zig"), .target = target, .optimize = optimize, .link_libc = true }),
        });
        test_step.dependOn(&b.addRunArtifact(with_libc).step);
        check.dependOn(&with_libc.step);
    }
    // FreeBSD and OpenBSD tell a program on AArch64 its features through libc, so the build that
    // asks is one that links it: compiled beside the other.
    if (target.result.cpu.arch == .aarch64 and (target.result.os.tag == .freebsd or target.result.os.tag == .openbsd)) {
        const module = testModule(b, p, target, optimize);
        module.link_libc = true;
        check.dependOn(&b.addTest(.{ .name = "ladar-asking-libc-tests", .filters = filters, .root_module = module }).step);
    }
    // The README's examples, run as part of the tests.
    const example = b.addExecutable(.{
        .name = "usage",
        .root_module = b.createModule(.{ .root_source_file = p.path("examples/usage.zig"), .target = target, .optimize = optimize, .imports = &.{.{ .name = "ladar", .module = package.module("ladar") }} }),
    });
    const examples = b.step("examples", "Build and run the usage example");
    examples.dependOn(&b.addRunArtifact(example).step);
    test_step.dependOn(examples);
    check.dependOn(&example.step);
    b.getInstallStep().dependOn(&tests.step);
    // A project that depends on ladar by path, with aegis to fetch: the build a consumer gets.
    tools.preflight.addConsumerCheck(b, p, .{ .package = "ladar", .program = p.path("ci/consumer.zig") });
    // CI's nightly run fuzzes the decoding property, which shakedown's check runs, and runs the
    // tests under ThreadSanitizer for the detection cell.
    tools.preflight.addCi(b, p, .{ .tests = test_step, .hardened = .{ .fuzz_step = "test", .tsan_step = "test" } });
}
