const std = @import("std");

pub fn build(b: *std.Build) void {
    const app = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = b.standardTargetOptions(.{}),
        .optimize = b.standardOptimizeOption(.{}),
        .link_libc = true,
    });
    app.addObjectFile(.{ .cwd_relative = "/lib64/libncursesw.so.6" });
    app.addObjectFile(.{ .cwd_relative = "/lib64/libtinfo.so.6" });
    const options = b.addOptions();
    options.addOption([]const u8, "version", @import("build.zig.zon").version);
    app.addOptions("package", options);

    const exe = b.addExecutable(.{ .name = "stride", .root_module = app });
    b.installArtifact(exe);

    const run = b.addRunArtifact(exe);
    run.addPassthruArgs();
    b.step("run", "Run Stride").dependOn(&run.step);

    const tests = b.addTest(.{ .root_module = app });
    b.step("test", "Run tests").dependOn(&b.addRunArtifact(tests).step);
}
