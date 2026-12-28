//! What each system's words say: the features, from the bits and names `table.zig` lists. Pure on
//! any target, so that every table is tested on every machine, on words worked out from the
//! manuals; `system.zig` asks for the words.
const std = @import("std");
const table = @import("table.zig");
const Feature = table.Feature;
const Set = table.Set;

/// What CPUID and XGETBV said: the words x86-64 detection reads. A leaf the processor does not
/// have is all zero.
pub const X86Words = struct {
    leaves: std.enums.EnumArray(table.X86Word, u32) = .initFill(0),
    /// XCR0's low word, the state the operating system saves; zero where OSXSAVE is clear.
    xcr0: u32 = 0,

    /// Reads them from `source`: `cpuid(leaf, subleaf)` gives EAX, EBX, ECX and EDX, and `xcr0()`
    /// XCR0's low word. A leaf past the highest there is is never asked for, as the processor
    /// answers it with another leaf's words; nor XCR0 where the operating system has not enabled
    /// XGETBV (OSXSAVE), which is an invalid instruction there.
    pub fn read(source: anytype) X86Words {
        var words: X86Words = .{};
        const highest = source.cpuid(0, 0)[0];
        const leaf1 = source.cpuid(1, 0);
        words.leaves.set(.leaf1_ecx, leaf1[2]);
        if (leaf1[2] & osxsave != 0) words.xcr0 = source.xcr0();
        if (highest >= 7) {
            const leaf7 = source.cpuid(7, 0);
            words.leaves.set(.leaf7_ebx, leaf7[1]);
            words.leaves.set(.leaf7_ecx, leaf7[2]);
            words.leaves.set(.leaf7_edx, leaf7[3]);
            // Leaf 7's EAX is its own highest subleaf.
            if (leaf7[0] >= 1) {
                const leaf7_1 = source.cpuid(7, 1);
                words.leaves.set(.leaf7_1_eax, leaf7_1[0]);
                words.leaves.set(.leaf7_1_edx, leaf7_1[3]);
            }
        }
        if (highestExtended(source) >= extended1) words.leaves.set(.extended1_ecx, source.cpuid(extended1, 0)[2]);
        return words;
    }
};

/// CPUID leaf 01H, ECX bit 27: the operating system has enabled XGETBV and saves what XCR0 names.
const osxsave: u32 = 1 << 27;
const extended1: u32 = 0x8000_0001;

/// The highest extended leaf, or zero where the processor has none: one that does not know leaf
/// 8000_0000H answers it with a word outside the extended range.
pub fn highestExtended(source: anytype) u32 {
    const highest = source.cpuid(0x8000_0000, 0)[0];
    return if (highest >= 0x8000_0000 and highest <= 0x8000_ffff) highest else 0;
}

/// Whether XCR0 says the operating system saves `state`: SDM volume 1, section 13.3 (SSE bit 1,
/// AVX bit 2, opmask, ZMM_Hi256 and Hi16_ZMM bits 5 to 7, XTILECFG and XTILEDATA bits 17 and 18).
fn saved(xcr0: u32, state: table.State) bool {
    const mask: u32 = switch (state) {
        .sse => return true,
        .avx => 0b110,
        .avx512 => 0b1110_0110,
        .tiles => 0b11 << 17,
    };
    return xcr0 & mask == mask;
}

/// The features CPUID's and XGETBV's words say.
pub fn x86(words: X86Words) Set {
    var set: Set = .empty;
    for (table.x86) |row| {
        if (row.bit) |bit| {
            if ((words.leaves.get(bit[0]) >> bit[1]) & 1 == 0) continue;
        }
        if (saved(words.xcr0, row.state)) set.insert(row.feature);
    }
    return table.settle(set);
}

/// The features AArch64's `AT_HWCAP` and `AT_HWCAP2` say, on Linux, FreeBSD and OpenBSD.
pub fn hwcap(first: u64, second: u64) Set {
    var set: Set = .empty;
    for (table.arm) |row| {
        if (first & row.hwcap == row.hwcap and second & row.hwcap2 == row.hwcap2) set.insert(row.feature);
    }
    return table.settle(set);
}

/// The features Darwin's sysctls say on AArch64, where `source.sysctlFlag(name)` is whether the
/// sysctl `name` is there and not zero.
pub fn darwin(source: anytype) Set {
    var set: Set = .empty;
    for (table.arm) |row| {
        const name = row.darwin orelse continue;
        if (source.sysctlFlag(name)) set.insert(row.feature);
    }
    return table.settle(set);
}

/// The features Windows says on AArch64, where `source.processorFeature(number)` is what
/// `IsProcessorFeaturePresent` answers.
pub fn windows(source: anytype) Set {
    var set: Set = .empty;
    for (table.arm) |row| {
        for (row.windows) |number| {
            if (source.processorFeature(number)) set.insert(row.feature);
        }
    }
    return table.settle(set);
}

/// What Linux's riscv_hwprobe and `AT_HWCAP` said on RISC-V.
pub const RiscvWords = struct {
    /// `RISCV_HWPROBE_KEY_IMA_EXT_0`'s value; zero where the kernel does not know the key.
    ima_ext_0: u64 = 0,
    /// `AT_HWCAP`: a bit for each single-letter extension.
    hwcap: u64 = 0,
};

/// The features they say. riscv_hwprobe's V is the processor's and the kernel's; whether this
/// process may use it is `AT_HWCAP`'s, whose V bit a kernel told to keep vectors off clears
/// (Documentation/arch/riscv/vector.rst).
pub fn riscv(words: RiscvWords) Set {
    var set: Set = .empty;
    for (table.riscv) |row| {
        if (words.ima_ext_0 & row.ima_ext_0 == row.ima_ext_0) set.insert(row.feature);
    }
    if (words.hwcap & (@as(u64, 1) << ('v' - 'a')) == 0) set.remove(.riscv_v);
    return table.settle(set);
}
