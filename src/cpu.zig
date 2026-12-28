//! The instruction-set extensions kernels beyond the target's baseline use,
//! as this CPU has them: a closed list per architecture. A feature the target guarantees is
//! known at compile time and costs nothing (`has` is comptime-true, no check
//! runs); any other is detected on first use and kept: one atomic cell,
//! written by whichever thread asks first (every writer writes the same
//! value). A feature neither guaranteed nor detectable on the target is
//! comptime-false, so a kernel that needs it is never referenced.
//!
//! Detection: CPUID and XGETBV on x86-64 (every OS); on AArch64 `sysctlbyname` on
//! Darwin, the auxiliary vector on Linux, FreeBSD and OpenBSD, `IsProcessorFeaturePresent` on
//! Windows; on RISC-V Linux's riscv_hwprobe. Elsewhere only what the target guarantees is used.
//! A feature is had only where the operating system keeps the registers it uses, and what it
//! needs is had too.
//!
//! A feature not listed is added here, with its detection on each OS (or a
//! line saying where only the baseline gives it), never detected by a
//! consumer itself. The kernels stay with their users, each a module built
//! with the feature enabled, since Zig sets CPU features per module.

const std = @import("std");
const builtin = @import("builtin");
const aegis = @import("aegis");
const decode = @import("decode.zig");
const system = @import("system.zig");
const table = @import("table.zig");

/// One extension, or a group the kernels need together. NEON (AArch64) and SSE2 (x86-64) are
/// their architectures' baselines and are not listed.
pub const Feature = table.Feature;
/// Several features at once: those `features` finds this CPU to have, or those the
/// target guarantees.
pub const Set = table.Set;

/// The features the target guarantees at compile time. AMX's are not among them on Linux and
/// Windows, whatever the target: a process has the tiles there only once it was given them.
pub const guaranteed: Set = blk: {
    @setEvalBranchQuota(1_000_000);
    var set: Set = .empty;
    const cpu = builtin.target.cpu;
    switch (cpu.arch) {
        .aarch64 => for (table.arm) |row| {
            if (cpu.features.isSuperSetOf(std.Target.aarch64.featureSet(row.target))) set.insert(row.feature);
        },
        .x86_64 => for (table.x86) |row| {
            if (cpu.features.isSuperSetOf(std.Target.x86.featureSet(row.target))) set.insert(row.feature);
        },
        .riscv64 => for (table.riscv) |row| {
            if (cpu.features.isSuperSetOf(std.Target.riscv.featureSet(row.target))) set.insert(row.feature);
        },
        else => {},
    }
    break :blk set.differenceWith(on_request);
};

/// The features a process must ask for: AMX's, where the system gives its tiles only so.
const on_request: Set = blk: {
    @setEvalBranchQuota(1_000_000);
    break :blk if (builtin.target.cpu.arch == .x86_64 and system.tiles_on_request) table.dependents(.initOne(.x86_amx_tile)) else .empty;
};

/// The features that can be found at run time on this target, and a kernel that needs one entered
/// from code built without it: those the system can answer for, and for all they need.
const detectable: Set = blk: {
    @setEvalBranchQuota(1_000_000);
    var set: Set = .empty;
    const os = builtin.target.os.tag;
    switch (builtin.target.cpu.arch) {
        .aarch64 => for (table.arm) |row| {
            if (if (os.isDarwin()) row.darwin != null else if (os == .windows) row.windows.len != 0 else system.has_hwcap) set.insert(row.feature);
        },
        .x86_64 => {
            for (table.x86) |row| set.insert(row.feature);
            // A 256-bit kernel keeps 32-byte vectors on its stack, which
            // the x86-64 ABI aligns only to 16 bytes. LLVM realigns the
            // frame of a function that needs more; Zig's own x86-64
            // backend (Debug's default on Linux) does not, and assumes
            // its caller left the stack as aligned as the kernel needs,
            // which code built for the baseline does not: an aligned
            // store then faults. Under that backend these kernels run
            // only where the target guarantees the feature, so every caller is
            // built with it too.
            if (builtin.zig_backend != .stage2_llvm) set = set.differenceWith(table.dependents(.initOne(.x86_avx)));
        },
        .riscv64 => if (os == .linux) {
            for (table.riscv) |row| set.insert(row.feature);
        },
        else => {},
    }
    break :blk table.settle(set.unionWith(guaranteed)).differenceWith(guaranteed);
};

/// The detected features, one bit each, with the highest saying that they have been detected. Only
/// an architecture with features listed has a word to keep, and each of those has 64-bit atomics.
const Word = if (asked.len == 0) u32 else u64;
const Detection = enum(Word) { pending = 0, _ };
var detected: aegis.Atomic(Detection) = .init(.pending);
const done: Word = 1 << (@bitSizeOf(Word) - 1);

/// The features a run-time question answers here, each by its bit's place in the word.
const asked: []const Feature = blk: {
    @setEvalBranchQuota(1_000_000);
    var list: [table.count]Feature = undefined;
    var len: usize = 0;
    for (std.enums.values(Feature)) |f| {
        if (!detectable.contains(f)) continue;
        list[len] = f;
        len += 1;
    }
    if (len >= 64) @compileError("more features than the word has bits for");
    const final = list[0..len].*;
    break :blk &final;
};

/// How the answer for a feature is come by on this target.
const Answer = union(enum) {
    guaranteed,
    /// By this bit of the word.
    detected: Word,
    /// By this bit of the word, and only once the process was given AMX's tiles.
    on_request: Word,
    absent,
};

/// Each feature's, by its number: settled once, so that asking costs a caller's
/// comptime evaluation nothing but the call.
const answers: [table.count]Answer = blk: {
    @setEvalBranchQuota(1_000_000);
    var all: [table.count]Answer = @splat(.absent);
    for (std.enums.values(Feature)) |f| {
        if (guaranteed.contains(f)) all[@backingInt(f)] = .guaranteed;
    }
    for (asked, 0..) |f, at| {
        const bit = @as(Word, 1) << at;
        all[@backingInt(f)] = if (on_request.contains(f)) .{ .on_request = bit } else .{ .detected = bit };
    }
    break :blk all;
};

/// Whether this CPU has `feature`. Inline, so that where the target settles the
/// answer it is comptime-known to the caller: `if (ladar.has(f)) return kernel();`
/// analyses the kernel only where the CPU may have `f`, and what stands in for
/// it only where the CPU may not.
pub inline fn has(comptime feature: Feature) bool {
    return switch (comptime answers[@backingInt(feature)]) {
        .guaranteed => true,
        .absent => false,
        .detected => |bit| current() & bit != 0,
        .on_request => |bit| current() & bit != 0 and tilesAllowed(),
    };
}

/// Whether `feature` can be had on this target at all: guaranteed, or found
/// at run time and a kernel that needs it entered from code built without
/// it. Comptime-known to the caller. A user builds a kernel module for a
/// feature only where this holds.
pub inline fn available(comptime feature: Feature) bool {
    return comptime answers[@backingInt(feature)] != .absent;
}

/// Every feature this CPU has that its kernels can use.
pub fn features() Set {
    if (comptime asked.len == 0) return guaranteed;
    const found = guaranteed.unionWith(setOf(current()));
    if (comptime on_request.eql(.empty)) return found;
    return if (found.contains(.x86_amx_tile) and !tilesAllowed()) found.differenceWith(on_request) else found;
}

/// The word of the detected features, detecting them where nobody has.
inline fn current() Word {
    const word = @backingInt(detected.load(.monotonic));
    return if (word & done != 0) word else first();
}

/// Detects the features and keeps them, unless another thread has.
fn first() Word {
    @branchHint(.cold);
    const word = wordOf(detect()) | done;
    const kept = detected.cmpxchgStrong(.pending, @fromBackingInt(word), .monotonic, .monotonic) orelse return word;
    return @backingInt(kept);
}

/// The bits of those of `set` that are asked for at run time.
fn wordOf(set: Set) Word {
    var word: Word = 0;
    for (asked, 0..) |f, at| {
        if (set.contains(f)) word |= @as(Word, 1) << @intCast(at); // safe: `asked` has fewer than the word has bits
    }
    return word;
}

fn setOf(word: Word) Set {
    var set: Set = .empty;
    for (asked, 0..) |f, at| {
        if ((word >> @intCast(at)) & 1 != 0) set.insert(f); // safe: `asked` has fewer than the word has bits
    }
    return set;
}

/// Every feature the processor and the operating system say.
fn detect() Set {
    const found: Set = switch (builtin.target.cpu.arch) {
        .aarch64 => if (comptime builtin.target.os.tag.isDarwin())
            decode.darwin(system)
        else if (comptime builtin.target.os.tag == .windows)
            decode.windows(system)
        else if (comptime system.has_hwcap) decode.hwcap(system.hwcap(), system.hwcap2()) else .empty,
        .x86_64 => decode.x86(.read(system)),
        .riscv64 => if (comptime builtin.target.os.tag == .linux) decode.riscv(riscvWords()) else .empty,
        else => .empty,
    };
    return table.settle(found.unionWith(guaranteed));
}

fn riscvWords() decode.RiscvWords {
    // RISCV_HWPROBE_KEY_BASE_BEHAVIOR, whose bit 0 says the base the extensions stand on (IMA),
    // and RISCV_HWPROBE_KEY_IMA_EXT_0 (asm/hwprobe.h).
    const values = system.hwprobe(2, .{ 3, 4 });
    const base = values[0] orelse 0;
    return .{ .ima_ext_0 = if (base & 1 != 0) values[1] orelse 0 else 0, .hwcap = system.hwcap() };
}

/// Whether the process has AMX's tiles, asked of the system once.
const Tiles = enum(u8) { unasked, refused, allowed };
var tiles: aegis.Atomic(Tiles) = .init(.unasked);

fn tilesAllowed() bool {
    switch (tiles.load(.monotonic)) {
        .unasked => {},
        .refused => return false,
        .allowed => return true,
    }
    const answer: Tiles = if (system.tilesAllowed()) .allowed else .refused;
    // `allowTiles` may have been given them meanwhile.
    return (tiles.cmpxchgStrong(.unasked, answer, .monotonic, .monotonic) orelse answer) == .allowed;
}

/// Asks the system for AMX's tiles for the whole process, and returns whether it has them:
/// `has(.x86_amx_tile)` from here on. Linux and Windows give them only to a process that asks,
/// since every thread's saved state and every signal's frame grow by 8 KiB with them, so `has`
/// says no to AMX until this was called: once, at the program's start, before its threads. False
/// where the CPU has no AMX and where the system refuses. On a system
/// that wants no asking it is `has(.x86_amx_tile)`.
pub fn allowTiles() bool {
    if (comptime on_request.contains(.x86_amx_tile) and available(.x86_amx_tile)) {
        const bit = comptime answers[@backingInt(Feature.x86_amx_tile)].on_request;
        if (current() & bit == 0) return false;
        if (system.allowTiles()) tiles.store(.allowed, .monotonic);
    }
    return has(.x86_amx_tile);
}

test "the detected features include the guaranteed ones, and asking twice gives the same set" {
    @setEvalBranchQuota(100_000);
    const found = features();
    try std.testing.expect(found.supersetOf(guaranteed));
    try std.testing.expect(found.eql(features()));
    inline for (comptime std.enums.values(Feature)) |f| try std.testing.expectEqual(found.contains(f), has(f));
}

test "a feature is had only where it is available, with all it needs, and the guaranteed ones always" {
    @setEvalBranchQuota(100_000);
    const set = features();
    inline for (comptime std.enums.values(Feature)) |f| {
        if (comptime guaranteed.contains(f)) {
            try std.testing.expect(available(f));
            try std.testing.expect(has(f));
        }
        if (comptime !available(f)) {
            try std.testing.expect(!has(f));
            try std.testing.expect(!set.contains(f));
        }
        for (table.needs(f)) |need| try std.testing.expect(!set.contains(f) or set.contains(need));
        // Each feature belongs to one architecture: on any other it is never available.
        const own: std.Target.Cpu.Arch = comptime if (std.mem.startsWith(u8, @tagName(f), "arm_")) .aarch64 else if (std.mem.startsWith(u8, @tagName(f), "x86_")) .x86_64 else .riscv64;
        if (comptime builtin.target.cpu.arch != own) try std.testing.expect(!available(f));
    }
}

test "what the target settles is comptime-known to the caller: a kernel for a feature it cannot have is never analysed, nor what stands in for one it guarantees" {
    @setEvalBranchQuota(100_000);
    // A branch the compiler analyses is a compile error here.
    inline for (comptime std.enums.values(Feature)) |f| {
        if (!available(f)) {
            if (has(f)) @compileError("a kernel for " ++ @tagName(f) ++ " is analysed where it cannot run");
        }
        if (comptime guaranteed.contains(f)) {
            if (!available(f)) @compileError(@tagName(f) ++ " is guaranteed, and asked for at run time");
            if (!has(f)) @compileError("a stand-in for " ++ @tagName(f) ++ " is analysed where the target guarantees it");
        }
    }
    // One architecture's features are never another's, so on every target some branch above was tried.
    const absent: Feature = if (builtin.target.cpu.arch == .x86_64) .arm_crc else .x86_avx2;
    if (has(absent)) @compileError("a kernel of another architecture is analysed");
}

test "on this machine, what the operating system reports agrees with the features" {
    // Every Apple silicon has these; Darwin's sysctl says so.
    if (builtin.target.cpu.arch == .aarch64 and builtin.target.os.tag == .macos) {
        inline for (.{ Feature.arm_crc, .arm_pmull, .arm_aes, .arm_sha1, .arm_sha2, .arm_sha3, .arm_dotprod, .arm_sha512, .arm_lse, .arm_lse2, .arm_rcpc, .arm_rdm, .arm_fp16, .arm_fhm, .arm_fcma, .arm_jscvt, .arm_flagm, .arm_dit }) |f| try std.testing.expect(has(f));
    }
}

test "on Linux for AArch64, the features are at least those the AT_HWCAP words say" {
    if (builtin.target.os.tag == .linux and builtin.target.cpu.arch == .aarch64) {
        try std.testing.expect(features().supersetOf(decode.hwcap(system.hwcap(), system.hwcap2())));
    }
}

test "on Windows, a processor feature is had where the system's own function reports it, whatever its number" {
    if (builtin.target.os.tag == .windows) {
        const windows = std.os.windows;
        const kernel32 = struct {
            extern "kernel32" fn IsProcessorFeaturePresent(feature: windows.PF) callconv(.winapi) windows.BOOL;
        };
        for (std.enums.values(windows.PF)) |feature| try std.testing.expectEqual(kernel32.IsProcessorFeaturePresent(feature).toBool(), system.processorFeature(feature));
        if (builtin.target.cpu.arch == .aarch64) {
            const reported = kernel32.IsProcessorFeaturePresent(.ARM_SHA3_INSTRUCTIONS_AVAILABLE).toBool();
            try std.testing.expectEqual(reported or comptime guaranteed.contains(.arm_sha3), has(.arm_sha3));
        }
    }
}

test "AMX is had only once the process was given its tiles, and only where the processor has them" {
    if (comptime on_request.eql(.empty)) return error.SkipZigTest;
    const allowed = allowTiles();
    try std.testing.expectEqual(allowed, has(.x86_amx_tile));
    try std.testing.expectEqual(allowed, features().contains(.x86_amx_tile));
    // The processor may have them and the system refuse; never the other way.
    try std.testing.expect(!allowed or decode.x86(.read(system)).contains(.x86_amx_tile));
    try std.testing.expectEqual(allowed, allowTiles());
}

test {
    _ = @import("decode_test.zig");
    _ = @import("hwcap_test.zig");
}
