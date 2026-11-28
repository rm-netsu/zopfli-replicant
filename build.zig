const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // The package is dependency-free: the RFC 1950 container computes
    // its Adler-32 checksum with the package's own port of upstream
    // zlib_container.c's routine (src/adler32.zig), exactly like
    // upstream Zopfli, which never calls zlib for it.

    // The single importable module of this package: the native Zopfli
    // engine covering every official historical release (1.0.0-1.0.3).
    // Its root (src/native.zig) forces every engine module into the
    // import graph, so consumers get full semantic analysis and test
    // builds collect every module's test blocks.
    const engine = b.addModule("zopfli-replicant", .{
        .root_source_file = b.path("src/native.zig"),
        .target = target,
        .optimize = optimize,
    });

    // Differential harness: compress stdin -> stdout exactly like the
    // official zopfli CLI (--zlib -c --i<iterations>), with the historical
    // release as the optional third argument. This is the executable the
    // differential suites (scripts/) drive; consumers of the package can
    // fetch it via `dependency.artifact("zzopfli")`.
    const zzopfli = b.addExecutable(.{
        .name = "zzopfli",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/zzopfli.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    zzopfli.root_module.addImport("zopfli-replicant", engine);
    addZopfliRuntime(zzopfli.root_module);
    b.installArtifact(zzopfli);

    // Kernel harness: feed binary frequency vectors on stdin, print the
    // length-limited Huffman code lengths produced by the native
    // katajainen.zig port (scripts/diff_katajainen.py compares against
    // the upstream C kernel).
    const zkatajainen = b.addExecutable(.{
        .name = "zkatajainen",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/zkatajainen.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    zkatajainen.root_module.addImport("katajainen", b.createModule(.{
        .root_source_file = b.path("src/katajainen.zig"),
        .target = target,
        .optimize = optimize,
    }));
    zkatajainen.root_module.link_libc = true;
    b.installArtifact(zkatajainen);

    // Unit tests of the engine: every module is forced into the import
    // graph by src/native.zig (mirroring the pre-extraction main.zig of
    // the enclosing zlib-fingerprint repository).
    const engine_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/native.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    addZopfliRuntime(engine_tests.root_module);
    const run_engine_tests = b.addRunArtifact(engine_tests);

    const test_step = b.step("test", "Run the zopfli-replicant engine tests");
    test_step.dependOn(&run_engine_tests.step);
}

/// Zopfli's complete pipeline — LZ77 optimization, block splitting,
/// package-merge code lengths and DEFLATE serialization — is native Zig.
/// Only libc (malloc/free/log) and libm are linked as runtime support;
/// no upstream algorithmic C source is compiled into the build.
fn addZopfliRuntime(module: *std.Build.Module) void {
    module.link_libc = true;
    module.linkSystemLibrary("m", .{});
}
