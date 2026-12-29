const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const lib = b.addModule("t3_semver", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const tests = b.addTest(.{ .root_module = lib });
    b.step("test", "Run semver tests").dependOn(&b.addRunArtifact(tests).step);

    const exe = b.addExecutable(.{
        .name = "t3-semver",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "t3_semver", .module = lib }},
        }),
    });
    // Only the CLI needs ICU. Consumers supply their own collation function.
    exe.root_module.link_libc = true;
    exe.root_module.addCSourceFile(.{ .file = b.path("src/collate.c"), .flags = &.{"-std=c11"} });
    exe.root_module.linkSystemLibrary("icui18n", .{});
    b.installArtifact(exe);
}
