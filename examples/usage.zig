const std = @import("std");
const ladar = @import("ladar");

pub fn main(init: std.process.Init) !void {
    const bytes = "every byte counts";
    std.debug.assert(sum(bytes) == sumPortable(bytes));
    // --- README:features ---
    // Every feature this CPU has: at least what the target guarantees.
    const have = ladar.features();
    std.debug.assert(have.supersetOf(ladar.guaranteed));
    // A set to keep or log; `has` is the one to branch on, comptime where it can be.
    std.debug.assert(have.contains(.x86_avx2) == ladar.has(.x86_avx2));
    // --- README:features ---

    // --- README:turn-off ---
    // Off for the whole process, with all that needs it: AVX2, FMA, AVX-512.
    const off = ladar.turnOff(.initOne(.x86_avx));
    // The portable sum is taken here, unless the target itself guarantees AVX2.
    std.debug.assert(sum(bytes) == sumPortable(bytes));
    off.restore();
    // --- README:turn-off ---
    std.debug.assert(ladar.features().eql(have));

    const io = init.io;
    // --- README:processor ---
    const this = ladar.processor();
    // Between two kernels that both run here: is this Arm's Neoverse V1?
    const v1 = switch (this.identity) {
        .arm => |core| core.implementer == 0x41 and core.part == 0xd40,
        else => false,
    };
    std.debug.assert(!v1 or ladar.available(.arm_crc));
    // Empty where the system has no name for it.
    std.debug.assert(this.name().len <= 64);
    // Half the first data cache, or a guess where the system does not say.
    const caches = try ladar.caches(io);
    const block = if (caches.data(1)) |first| first.size.raw() / 2 else 16 * 1024;
    std.debug.assert(block > 0);
    // --- README:processor ---
}

// --- README:dispatch ---
fn sum(bytes: []const u8) u32 {
    // The wide kernel is referenced only where the target can have AVX2 at all,
    // and entered only where this CPU has it; anywhere else, the portable one.
    if (ladar.has(.x86_avx2)) return sumWide(bytes);
    return sumPortable(bytes);
}
// --- README:dispatch ---

/// Stands for a kernel in a module of its own, built with AVX2 enabled
/// (Zig sets CPU features per module).
fn sumWide(bytes: []const u8) u32 {
    return sumPortable(bytes);
}

fn sumPortable(bytes: []const u8) u32 {
    var total: u32 = 0;
    for (bytes) |b| total += b;
    return total;
}
