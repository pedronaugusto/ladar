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
//! `turnOff` takes features away again, for a test of the kernel that stands in or for a program
//! that must do without one. `processor` and `caches` say which processor this is and what caches
//! it has.
//!
//! A feature not listed is added here, with its detection on each OS (or a
//! line saying where only the baseline gives it), never detected by a
//! consumer itself. The kernels stay with their users, each a module built
//! with the feature enabled, since Zig sets CPU features per module.

const std = @import("std");
const builtin = @import("builtin");
const aegis = @import("aegis");
const decode = @import("decode.zig");
const model = @import("processor.zig");
const system = @import("system.zig");
const table = @import("table.zig");

/// One extension, or a group the kernels need together. NEON (AArch64) and SSE2 (x86-64) are
/// their architectures' baselines and are not listed.
pub const Feature = table.Feature;
/// Several features at once: those `features` finds this CPU to have, or those the
/// target guarantees.
pub const Set = table.Set;

/// Which processor this is, as its maker numbers it, and the name it is sold under.
pub const Processor = model.Processor;
/// A processor's own numbers, as its architecture gives them.
pub const Identity = model.Identity;
/// One cache.
pub const Cache = model.Cache;
/// The caches of a processor.
pub const Caches = model.Caches;
/// Which processor this is: a choice between kernels that both run, or a report. What it can
/// execute is `has`'s to say.
pub const processor = model.processor;
/// The caches this processor has.
pub const caches = model.caches;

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

/// Every feature this CPU has that its kernels can use, without those turned off.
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

/// Detects the features and keeps them, unless another thread has: what it kept may since have
/// lost a feature to `turnOff`.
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

/// Every feature the processor and the operating system say, whatever was turned off.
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

/// What `turnOff` did, for a test to undo.
pub const TurnedOff = struct {
    /// The features it turned off: those asked for and those that need one of them, as far as
    /// this CPU had them and they were still on.
    taken: Set,
    /// The features it could not turn off, since the target guarantees them: the whole program is
    /// compiled with them, and `has` is comptime-true.
    kept: Set,

    /// Has the CPU's answer for `taken` again. Only what the processor and the operating system
    /// say, asked anew, comes back, and nothing that needs a feature still off. Calls of `turnOff`
    /// that overlap are undone last first.
    pub fn restore(self: TurnedOff) void {
        if (comptime asked.len == 0) return;
        const found = self.taken.intersectWith(detect());
        var seen = current();
        while (true) {
            const settled = table.settle(setOf(seen).unionWith(found).unionWith(guaranteed));
            seen = @backingInt(detected.cmpxchgWeak(@fromBackingInt(seen), @fromBackingInt(wordOf(settled) | done), .monotonic, .monotonic) orelse return);
        }
    }
};

/// Turns `these` off for the whole process, with every feature that needs one of them: from here
/// `has` and `features` answer as on a CPU without them. A program does it at its start, before
/// anything has chosen a kernel, to do without a feature; a test does it to run the kernel that
/// stands in, and `restore`s. What was chosen before the call stays chosen: a kernel kept in a
/// variable is not looked at again.
///
/// Nothing is ever turned on: a feature this CPU does not have stays as it is. One the target
/// guarantees cannot be turned off and is in `kept`: build for an older target to test without it.
pub fn turnOff(these: Set) TurnedOff {
    const going = table.dependents(these);
    const kept = going.intersectWith(guaranteed);
    if (comptime asked.len == 0) return .{ .taken = .empty, .kept = kept };
    const mask = wordOf(going);
    var seen = current();
    while (true) {
        seen = @backingInt(detected.cmpxchgWeak(@fromBackingInt(seen), @fromBackingInt(seen & ~mask), .monotonic, .monotonic) orelse break);
    }
    return .{ .taken = setOf(seen & mask), .kept = kept };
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
/// where the CPU has no AMX, where it was turned off, and where the system refuses. On a system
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

/// Turns `f` off, looks at every answer, and has it again.
fn withoutFeature(comptime f: Feature, before: Set) !void {
    const going = table.dependents(.initOne(f));
    // What the processor and the system say, AMX's among it before its tiles were asked for.
    const held = setOf(current());
    const off = turnOff(.initOne(f));
    defer off.restore();
    try std.testing.expect(off.kept.eql(going.intersectWith(guaranteed)));
    try std.testing.expect(off.taken.eql(held.intersectWith(going)));
    // What depends on it went with it, and nothing else changed: nothing was turned on.
    try std.testing.expect(features().eql(before.differenceWith(off.taken)));
    try std.testing.expectEqual(comptime guaranteed.contains(f), has(f));
}

test "a feature turned off is off with everything that needs it until it is restored, and the target's own stay" {
    @setEvalBranchQuota(1_000_000);
    const before = features();
    inline for (comptime std.enums.values(Feature)) |f| {
        try withoutFeature(f, before);
        try std.testing.expect(features().eql(before));
    }
    // All at once: what is left is what the target guarantees.
    const off = turnOff(.full);
    try std.testing.expect(features().eql(guaranteed));
    // Off already, so nothing more is taken, and restoring that gives nothing back.
    const again = turnOff(.full);
    try std.testing.expect(again.taken.eql(.empty));
    again.restore();
    try std.testing.expect(features().eql(guaranteed));
    off.restore();
    try std.testing.expect(features().eql(before));
}

test "restoring never turns on what this CPU does not have, nor what needs a feature still off" {
    const before = features();
    const forged: TurnedOff = .{ .taken = .full, .kept = .empty };
    forged.restore();
    try std.testing.expect(features().eql(before));

    if (builtin.target.cpu.arch == .x86_64) {
        // Undone in the wrong order: AVX2 alone stays off, since AVX is.
        const wide = turnOff(.initOne(.x86_avx2));
        const all = turnOff(.initOne(.x86_avx));
        wide.restore();
        try std.testing.expect(!features().contains(.x86_avx2) or comptime guaranteed.contains(.x86_avx));
        all.restore();
        wide.restore();
        try std.testing.expect(features().eql(before));
    }
}

test "AMX is had only once the process was given its tiles, and not where it was turned off" {
    if (comptime on_request.eql(.empty)) return error.SkipZigTest;
    const off = turnOff(.initOne(.x86_amx_tile));
    try std.testing.expect(!allowTiles());
    off.restore();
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
    _ = @import("processor_test.zig");
}
