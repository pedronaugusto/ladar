//! Linux's AT_HWCAP word beside the one the kernel shows. libc holds the auxiliary vector of a
//! program that links it, and std's start code that of one that does not, so these tests are a
//! root of their own as well, built with libc: the others ask nothing that libc changes.
const std = @import("std");
const builtin = @import("builtin");
const system = @import("system.zig");

test "on Linux, the AT_HWCAP word is had where the kernel gave the process one, and on AArch64 is that word, with libc and without" {
    if (builtin.target.os.tag == .linux) {
        // The vector as the kernel shows it: pairs of words, a kind and its value.
        var buffer: [4096]u8 = undefined;
        const vector = try std.Io.Dir.cwd().readFile(std.testing.io, "/proc/self/auxv", &buffer);
        const word = @sizeOf(usize);
        const endian = builtin.target.cpu.arch.endian();
        var given: usize = 0;
        var at: usize = 0;
        while (at + 2 * word <= vector.len) : (at += 2 * word) {
            if (std.mem.readInt(usize, vector[at..][0..word], endian) == std.elf.AT.HWCAP) given = std.mem.readInt(usize, vector[at + word ..][0..word], endian);
        }
        // On x86-64, where ladar asks CPUID instead, glibc's getauxval gives a word of its own for this kind.
        try std.testing.expectEqual(given != 0, system.hwcap() != 0);
        if (builtin.target.cpu.arch == .aarch64) try std.testing.expectEqual(given, system.hwcap());
    }
}
