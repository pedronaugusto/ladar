//! The decoding against tables of the manuals' bits written out a second time, on words made from
//! them: each feature's bit alone, everything but it, and any words.
const std = @import("std");
const decode = @import("decode.zig");
const shakedown = @import("shakedown");
const table = @import("table.zig");
const Feature = table.Feature;
const Set = table.Set;

/// A processor made of CPUID's words, which stops a test that asks what a real one must not be
/// asked: a leaf past its highest, or XCR0 with OSXSAVE clear.
const Made = struct {
    /// Leaf 0's EAX and leaf 8000_0000H's.
    highest: u32 = 0x20,
    highest_extended: u32 = 0x8000_0008,
    leaf1: [4]u32 = @splat(0),
    /// Leaf 7's subleaves; the first's EAX is the highest of them.
    leaf7: [2][4]u32 = .{ .{ 1, 0, 0, 0 }, @splat(0) },
    extended1: [4]u32 = @splat(0),
    saved: u32 = 0,

    pub fn cpuid(self: *const Made, leaf: u32, subleaf: u32) [4]u32 {
        if (leaf < 0x8000_0000 and leaf > self.highest) @panic("a leaf past the highest was asked for");
        if (leaf > 0x8000_0000 and leaf > self.highest_extended) @panic("an extended leaf past the highest was asked for");
        return switch (leaf) {
            0 => .{ self.highest, 0, 0, 0 },
            1 => self.leaf1,
            7 => if (subleaf <= self.leaf7[0][0]) self.leaf7[subleaf] else @panic("a subleaf past the highest was asked for"),
            0x8000_0000 => .{ self.highest_extended, 0, 0, 0 },
            0x8000_0001 => self.extended1,
            else => @splat(0),
        };
    }

    pub fn xcr0(self: *const Made) u32 {
        if (self.leaf1[2] & (1 << 27) == 0) @panic("XGETBV without OSXSAVE is an invalid instruction");
        return self.saved;
    }

    fn word(self: *Made, leaf: u32, subleaf: u32, register: u2) *u32 {
        return switch (leaf) {
            1 => &self.leaf1[register],
            7 => &self.leaf7[subleaf][register],
            0x8000_0001 => &self.extended1[register],
            else => unreachable, // unreachable: the tables below name these three
        };
    }

    fn set(self: *Made, bit: Bit, on: bool) void {
        const place = self.word(bit.leaf, bit.subleaf, bit.register);
        const one = @as(u32, 1) << bit.at;
        if (on) place.* |= one else place.* &= ~one;
    }

    fn features(self: *const Made) Set {
        return decode.x86(.read(self));
    }
};

const ebx = 1;
const ecx = 2;
const edx = 3;

const Bit = struct { feature: Feature, leaf: u32, subleaf: u32 = 0, register: u2, at: u5 };

/// SDM volume 2A, CPUID, tables 3-10 and 3-8; leaf 8000_0001H also APM volume 3, appendix E.4.2.
const x86_bits = [_]Bit{
    .{ .feature = .x86_sse3, .leaf = 1, .register = ecx, .at = 0 },
    .{ .feature = .x86_pclmul, .leaf = 1, .register = ecx, .at = 1 },
    .{ .feature = .x86_ssse3, .leaf = 1, .register = ecx, .at = 9 },
    .{ .feature = .x86_fma, .leaf = 1, .register = ecx, .at = 12 },
    .{ .feature = .x86_cx16, .leaf = 1, .register = ecx, .at = 13 },
    .{ .feature = .x86_sse41, .leaf = 1, .register = ecx, .at = 19 },
    .{ .feature = .x86_sse42, .leaf = 1, .register = ecx, .at = 20 },
    .{ .feature = .x86_movbe, .leaf = 1, .register = ecx, .at = 22 },
    .{ .feature = .x86_popcnt, .leaf = 1, .register = ecx, .at = 23 },
    .{ .feature = .x86_aes, .leaf = 1, .register = ecx, .at = 25 },
    .{ .feature = .x86_avx, .leaf = 1, .register = ecx, .at = 28 },
    .{ .feature = .x86_f16c, .leaf = 1, .register = ecx, .at = 29 },
    .{ .feature = .x86_rdrand, .leaf = 1, .register = ecx, .at = 30 },
    .{ .feature = .x86_bmi1, .leaf = 7, .register = ebx, .at = 3 },
    .{ .feature = .x86_avx2, .leaf = 7, .register = ebx, .at = 5 },
    .{ .feature = .x86_bmi2, .leaf = 7, .register = ebx, .at = 8 },
    .{ .feature = .x86_avx512f, .leaf = 7, .register = ebx, .at = 16 },
    .{ .feature = .x86_avx512dq, .leaf = 7, .register = ebx, .at = 17 },
    .{ .feature = .x86_rdseed, .leaf = 7, .register = ebx, .at = 18 },
    .{ .feature = .x86_adx, .leaf = 7, .register = ebx, .at = 19 },
    .{ .feature = .x86_avx512ifma, .leaf = 7, .register = ebx, .at = 21 },
    .{ .feature = .x86_avx512cd, .leaf = 7, .register = ebx, .at = 28 },
    .{ .feature = .x86_sha, .leaf = 7, .register = ebx, .at = 29 },
    .{ .feature = .x86_avx512bw, .leaf = 7, .register = ebx, .at = 30 },
    .{ .feature = .x86_avx512vl, .leaf = 7, .register = ebx, .at = 31 },
    .{ .feature = .x86_avx512vbmi, .leaf = 7, .register = ecx, .at = 1 },
    .{ .feature = .x86_avx512vbmi2, .leaf = 7, .register = ecx, .at = 6 },
    .{ .feature = .x86_gfni, .leaf = 7, .register = ecx, .at = 8 },
    .{ .feature = .x86_vaes, .leaf = 7, .register = ecx, .at = 9 },
    .{ .feature = .x86_vpclmul, .leaf = 7, .register = ecx, .at = 10 },
    .{ .feature = .x86_avx512vnni, .leaf = 7, .register = ecx, .at = 11 },
    .{ .feature = .x86_avx512bitalg, .leaf = 7, .register = ecx, .at = 12 },
    .{ .feature = .x86_avx512vpopcntdq, .leaf = 7, .register = ecx, .at = 14 },
    .{ .feature = .x86_avx512vp2intersect, .leaf = 7, .register = edx, .at = 8 },
    .{ .feature = .x86_amx_bf16, .leaf = 7, .register = edx, .at = 22 },
    .{ .feature = .x86_avx512fp16, .leaf = 7, .register = edx, .at = 23 },
    .{ .feature = .x86_amx_tile, .leaf = 7, .register = edx, .at = 24 },
    .{ .feature = .x86_amx_int8, .leaf = 7, .register = edx, .at = 25 },
    .{ .feature = .x86_sha512, .leaf = 7, .subleaf = 1, .register = 0, .at = 0 },
    .{ .feature = .x86_sm3, .leaf = 7, .subleaf = 1, .register = 0, .at = 1 },
    .{ .feature = .x86_sm4, .leaf = 7, .subleaf = 1, .register = 0, .at = 2 },
    .{ .feature = .x86_avxvnni, .leaf = 7, .subleaf = 1, .register = 0, .at = 4 },
    .{ .feature = .x86_avx512bf16, .leaf = 7, .subleaf = 1, .register = 0, .at = 5 },
    .{ .feature = .x86_amx_fp16, .leaf = 7, .subleaf = 1, .register = 0, .at = 21 },
    .{ .feature = .x86_avxifma, .leaf = 7, .subleaf = 1, .register = 0, .at = 23 },
    .{ .feature = .x86_avxvnniint8, .leaf = 7, .subleaf = 1, .register = edx, .at = 4 },
    .{ .feature = .x86_avxneconvert, .leaf = 7, .subleaf = 1, .register = edx, .at = 5 },
    .{ .feature = .x86_amx_complex, .leaf = 7, .subleaf = 1, .register = edx, .at = 8 },
    .{ .feature = .x86_avxvnniint16, .leaf = 7, .subleaf = 1, .register = edx, .at = 10 },
    .{ .feature = .x86_sahf, .leaf = 0x8000_0001, .register = ecx, .at = 0 },
    .{ .feature = .x86_lzcnt, .leaf = 0x8000_0001, .register = ecx, .at = 5 },
};

/// The features that have no bit of their own, and are had when these are.
const x86_groups = [_]struct { Feature, []const Feature }{
    .{ .x86_bmi2_adx, &.{ .x86_bmi2, .x86_adx } },
    .{ .x86_v2, &.{ .x86_cx16, .x86_sahf, .x86_popcnt, .x86_sse3, .x86_sse41, .x86_sse42, .x86_ssse3 } },
    .{ .x86_v3, &.{ .x86_v2, .x86_avx, .x86_avx2, .x86_bmi1, .x86_bmi2, .x86_f16c, .x86_fma, .x86_lzcnt, .x86_movbe } },
    .{ .x86_v4, &.{ .x86_v3, .x86_avx512f, .x86_avx512bw, .x86_avx512cd, .x86_avx512dq, .x86_avx512vl } },
};

/// XCR0 with SSE, AVX, AVX-512 and AMX state saved.
const all_saved: u32 = 0x7 | (0x7 << 5) | (0x3 << 17);

/// A processor with every feature listed, and nothing else.
fn whole() Made {
    var made: Made = .{ .saved = all_saved };
    for (x86_bits) |bit| made.set(bit, true);
    made.leaf1[2] |= 1 << 27;
    return made;
}

fn archSet(comptime rows: anytype) Set {
    var set: Set = .empty;
    for (rows) |row| set.insert(row.feature);
    return set;
}

/// `feature` and all it needs, in turn.
fn closure(feature: Feature) Set {
    var set: Set = .initOne(feature);
    for (table.needs(feature)) |need| set.setUnion(closure(need));
    return set;
}

test "a processor with every x86-64 bit has every feature, and without one bit all but what needs it" {
    var made = whole();
    try std.testing.expect(made.features().eql(archSet(table.x86)));
    for (x86_bits) |bit| {
        made.set(bit, false);
        defer made.set(bit, true);
        try std.testing.expect(made.features().eql(archSet(table.x86).differenceWith(table.dependents(.initOne(bit.feature)))));
    }
}

test "an x86-64 feature is had by its own bit and those of what it needs, and no other" {
    for (x86_bits) |own| {
        const with = closure(own.feature);
        var made: Made = .{ .saved = all_saved };
        made.leaf1[2] |= 1 << 27;
        for (x86_bits) |bit| {
            if (with.contains(bit.feature)) made.set(bit, true);
        }
        const had = made.features();
        try std.testing.expect(had.supersetOf(with));
        // What came with them is only a group they make up.
        const more = had.differenceWith(with);
        var rest = more.iterator();
        while (rest.next()) |feature| try std.testing.expect(grouped(feature));
    }
}

fn grouped(feature: Feature) bool {
    for (x86_groups) |group| {
        if (group[0] == feature) return true;
    }
    return false;
}

test "a group and a level are had exactly when their members are" {
    for (x86_groups) |group| {
        const with = closure(group[0]);
        for (group[1]) |member| try std.testing.expect(with.contains(member));
        // And of what the table adds, everything is needed by a member the source names.
        var named: Set = .initOne(group[0]);
        for (group[1]) |member| named.setUnion(closure(member));
        try std.testing.expect(with.eql(named));
    }
}

test "vectors and tiles are had only where the operating system saves their state" {
    var made = whole();
    const every = archSet(table.x86);
    const avx = table.dependents(.initOne(.x86_avx));
    const avx512 = table.dependents(.initOne(.x86_avx512f));
    const tiles = table.dependents(.initOne(.x86_amx_tile));
    const cases = [_]struct { u32, Set }{
        // x87 and SSE alone, and AVX without SSE, which no system sets.
        .{ 0x3, every.differenceWith(avx).differenceWith(tiles) },
        .{ 0x5, every.differenceWith(avx).differenceWith(tiles) },
        .{ 0x7, every.differenceWith(avx512).differenceWith(tiles) },
        // AVX-512 with each of its three states missing.
        .{ 0x7 | (0x6 << 5), every.differenceWith(avx512).differenceWith(tiles) },
        .{ 0x7 | (0x5 << 5), every.differenceWith(avx512).differenceWith(tiles) },
        .{ 0x7 | (0x3 << 5), every.differenceWith(avx512).differenceWith(tiles) },
        .{ 0xe7, every.differenceWith(tiles) },
        // The tiles' configuration without their data.
        .{ 0xe7 | (1 << 17), every.differenceWith(tiles) },
        .{ 0xe7 | (3 << 17), every },
    };
    for (cases) |case| {
        made.saved = case[0];
        try std.testing.expect(made.features().eql(case[1]));
    }
    // With OSXSAVE clear, XCR0 is not asked for at all.
    made.leaf1[2] &= ~@as(u32, 1 << 27);
    try std.testing.expect(made.features().eql(every.differenceWith(avx).differenceWith(tiles)));
}

test "a leaf the processor does not have says nothing, and is not asked for" {
    var made = whole();
    var leaf7: Set = .empty;
    var second: Set = .empty;
    var extended: Set = .empty;
    for (x86_bits) |bit| {
        if (bit.leaf == 7) leaf7.insert(bit.feature);
        if (bit.leaf == 7 and bit.subleaf == 1) second.insert(bit.feature);
        if (bit.leaf == 0x8000_0001) extended.insert(bit.feature);
    }
    const every = archSet(table.x86);
    made.leaf7[0][0] = 0;
    try std.testing.expect(made.features().eql(every.differenceWith(table.dependents(second))));
    made.highest = 6;
    try std.testing.expect(made.features().eql(every.differenceWith(table.dependents(leaf7))));
    // An old processor's word for leaf 8000_0000H is no leaf number.
    for ([_]u32{ 0, 0x8000_0000, 0x0000_0683, 0xffff_ffff }) |word| {
        made = whole();
        made.highest_extended = word;
        try std.testing.expect(made.features().eql(every.differenceWith(table.dependents(extended))));
    }
}

/// asm/hwcap.h for arm64: `HWCAP_` and `HWCAP2_` bits, by feature. FreeBSD's and OpenBSD's
/// machine/elf.h have the same.
const arm_bits = [_]struct { feature: Feature, hwcap: []const u6 = &.{}, hwcap2: []const u6 = &.{} }{
    .{ .feature = .arm_aes, .hwcap = &.{3} },
    .{ .feature = .arm_pmull, .hwcap = &.{4} },
    .{ .feature = .arm_sha1, .hwcap = &.{5} },
    .{ .feature = .arm_sha2, .hwcap = &.{6} },
    .{ .feature = .arm_crc, .hwcap = &.{7} },
    .{ .feature = .arm_lse, .hwcap = &.{8} },
    .{ .feature = .arm_fp16, .hwcap = &.{ 9, 10 } },
    .{ .feature = .arm_rdm, .hwcap = &.{12} },
    .{ .feature = .arm_jscvt, .hwcap = &.{13} },
    .{ .feature = .arm_fcma, .hwcap = &.{14} },
    .{ .feature = .arm_rcpc, .hwcap = &.{15} },
    .{ .feature = .arm_sha3, .hwcap = &.{17} },
    .{ .feature = .arm_sm3, .hwcap = &.{18} },
    .{ .feature = .arm_sm4, .hwcap = &.{19} },
    .{ .feature = .arm_dotprod, .hwcap = &.{20} },
    .{ .feature = .arm_sha512, .hwcap = &.{21} },
    .{ .feature = .arm_sve, .hwcap = &.{22} },
    .{ .feature = .arm_fhm, .hwcap = &.{23} },
    .{ .feature = .arm_dit, .hwcap = &.{24} },
    .{ .feature = .arm_lse2, .hwcap = &.{25} },
    .{ .feature = .arm_rcpc2, .hwcap = &.{26} },
    .{ .feature = .arm_flagm, .hwcap = &.{27} },
    .{ .feature = .arm_sve2, .hwcap2 = &.{1} },
    .{ .feature = .arm_sve_aes, .hwcap2 = &.{2} },
    .{ .feature = .arm_sve_pmull128, .hwcap2 = &.{3} },
    .{ .feature = .arm_sve_bitperm, .hwcap2 = &.{4} },
    .{ .feature = .arm_sve_sha3, .hwcap2 = &.{5} },
    .{ .feature = .arm_sve_sm4, .hwcap2 = &.{6} },
    .{ .feature = .arm_flagm2, .hwcap2 = &.{7} },
    .{ .feature = .arm_frintts, .hwcap2 = &.{8} },
    .{ .feature = .arm_sve_f32mm, .hwcap2 = &.{10} },
    .{ .feature = .arm_sve_f64mm, .hwcap2 = &.{11} },
    .{ .feature = .arm_i8mm, .hwcap2 = &.{13} },
    .{ .feature = .arm_bf16, .hwcap2 = &.{14} },
    .{ .feature = .arm_rng, .hwcap2 = &.{16} },
    .{ .feature = .arm_sme, .hwcap2 = &.{23} },
    .{ .feature = .arm_sme_i16i64, .hwcap2 = &.{24} },
    .{ .feature = .arm_sme_f64f64, .hwcap2 = &.{25} },
    .{ .feature = .arm_sme_fa64, .hwcap2 = &.{30} },
    .{ .feature = .arm_cssc, .hwcap2 = &.{34} },
    .{ .feature = .arm_sve2p1, .hwcap2 = &.{36} },
    .{ .feature = .arm_sme2, .hwcap2 = &.{37} },
    .{ .feature = .arm_sme2p1, .hwcap2 = &.{38} },
    .{ .feature = .arm_mops, .hwcap2 = &.{43} },
    .{ .feature = .arm_rcpc3, .hwcap2 = &.{46} },
    .{ .feature = .arm_lse128, .hwcap2 = &.{47} },
};

fn mask(bits: []const u6) u64 {
    var word: u64 = 0;
    for (bits) |at| word |= @as(u64, 1) << at;
    return word;
}

test "each AT_HWCAP and AT_HWCAP2 bit is its feature's, and without it all but what needs it" {
    var first: u64 = 0;
    var second: u64 = 0;
    for (arm_bits) |row| {
        first |= mask(row.hwcap);
        second |= mask(row.hwcap2);
    }
    const every = archSet(table.arm);
    try std.testing.expect(decode.hwcap(first, second).eql(every));
    try std.testing.expect(decode.hwcap(0, 0).eql(.empty));
    for (arm_bits) |row| {
        const less = every.differenceWith(table.dependents(.initOne(row.feature)));
        // Every bit a feature names is needed: FP16's scalar half alone is not FP16.
        for (row.hwcap) |at| try std.testing.expect(decode.hwcap(first & ~mask(&.{at}), second).eql(less));
        for (row.hwcap2) |at| try std.testing.expect(decode.hwcap(first, second & ~mask(&.{at})).eql(less));
    }
}

/// A Darwin that has every sysctl asked for, but one.
const Sysctls = struct {
    without: []const u8 = "",
    pub fn sysctlFlag(self: Sysctls, name: [:0]const u8) bool {
        return !std.mem.eql(u8, self.without, name);
    }
};

test "each of Darwin's names is its feature's, and a feature it has no name for is not had" {
    // arm/cpu_capabilities_public.h names the bits as the sysctls are named.
    const names = [_]struct { [:0]const u8, Feature }{
        .{ "hw.optional.armv8_crc32", .arm_crc },
        .{ "hw.optional.arm.FEAT_FlagM", .arm_flagm },
        .{ "hw.optional.arm.FEAT_FlagM2", .arm_flagm2 },
        .{ "hw.optional.arm.FEAT_FHM", .arm_fhm },
        .{ "hw.optional.arm.FEAT_DotProd", .arm_dotprod },
        .{ "hw.optional.arm.FEAT_SHA3", .arm_sha3 },
        .{ "hw.optional.arm.FEAT_RDM", .arm_rdm },
        .{ "hw.optional.arm.FEAT_LSE", .arm_lse },
        .{ "hw.optional.arm.FEAT_SHA256", .arm_sha2 },
        .{ "hw.optional.arm.FEAT_SHA512", .arm_sha512 },
        .{ "hw.optional.arm.FEAT_SHA1", .arm_sha1 },
        .{ "hw.optional.arm.FEAT_AES", .arm_aes },
        .{ "hw.optional.arm.FEAT_PMULL", .arm_pmull },
        .{ "hw.optional.arm.FEAT_FRINTTS", .arm_frintts },
        .{ "hw.optional.arm.FEAT_LRCPC", .arm_rcpc },
        .{ "hw.optional.arm.FEAT_LRCPC2", .arm_rcpc2 },
        .{ "hw.optional.arm.FEAT_FCMA", .arm_fcma },
        .{ "hw.optional.arm.FEAT_JSCVT", .arm_jscvt },
        .{ "hw.optional.arm.FEAT_BF16", .arm_bf16 },
        .{ "hw.optional.arm.FEAT_I8MM", .arm_i8mm },
        .{ "hw.optional.arm.FEAT_LSE2", .arm_lse2 },
        .{ "hw.optional.arm.FEAT_DIT", .arm_dit },
        .{ "hw.optional.arm.FEAT_FP16", .arm_fp16 },
        .{ "hw.optional.arm.FEAT_CSSC", .arm_cssc },
        .{ "hw.optional.arm.FEAT_SME", .arm_sme },
        .{ "hw.optional.arm.FEAT_SME2", .arm_sme2 },
        .{ "hw.optional.arm.FEAT_SME2p1", .arm_sme2p1 },
        .{ "hw.optional.arm.FEAT_SME_F64F64", .arm_sme_f64f64 },
        .{ "hw.optional.arm.FEAT_SME_I16I64", .arm_sme_i16i64 },
    };
    var every: Set = .empty;
    for (names) |name| every.insert(name[1]);
    try std.testing.expect(decode.darwin(Sysctls{}).eql(every));
    for (names) |name| {
        const had = decode.darwin(Sysctls{ .without = name[0] });
        try std.testing.expect(had.eql(every.differenceWith(table.dependents(.initOne(name[1])))));
    }
}

/// A Windows that has the processor features numbered in `present` (winnt.h).
const Numbers = struct {
    present: []const u32,
    pub fn processorFeature(self: Numbers, feature: std.os.windows.PF) bool {
        return std.mem.findScalar(u32, self.present, @backingInt(feature)) != null;
    }
};

test "Windows' flags on AArch64 say what winnt.h names, one for the whole cryptographic extension" {
    const cases = [_]struct { []const u32, []const Feature }{
        .{ &.{}, &.{} },
        .{ &.{31}, &.{.arm_crc} },
        .{ &.{30}, &.{ .arm_aes, .arm_pmull, .arm_sha1, .arm_sha2 } },
        .{ &.{34}, &.{.arm_lse} },
        .{ &.{43}, &.{.arm_dotprod} },
        .{ &.{44}, &.{.arm_jscvt} },
        .{ &.{45}, &.{.arm_rcpc} },
        .{ &.{62}, &.{.arm_lse2} },
        .{ &.{ 30, 64 }, &.{ .arm_aes, .arm_pmull, .arm_sha1, .arm_sha2, .arm_sha3 } },
        .{ &.{ 30, 65 }, &.{ .arm_aes, .arm_pmull, .arm_sha1, .arm_sha2, .arm_sha512 } },
        // SHA3 needs SHA-256.
        .{ &.{64}, &.{} },
        .{ &.{66}, &.{.arm_i8mm} },
        .{ &.{67}, &.{.arm_fp16} },
        .{ &.{68}, &.{.arm_bf16} },
        // SVE says FP16 too, for a Windows older than FP16's own flag.
        .{ &.{46}, &.{ .arm_fp16, .arm_sve } },
        .{ &.{ 46, 47 }, &.{ .arm_fp16, .arm_sve, .arm_sve2 } },
        .{ &.{47}, &.{} },
        .{ &.{ 46, 47, 48, 51, 58, 59 }, &.{ .arm_fp16, .arm_sve, .arm_sve2, .arm_sve2p1, .arm_sve_bitperm, .arm_sve_f32mm, .arm_sve_f64mm } },
        // Windows has no flag for SM4, which SVE's SM4 instructions need.
        .{ &.{ 46, 47, 56 }, &.{ .arm_fp16, .arm_sve, .arm_sve2 } },
        .{ &.{ 67, 68, 70, 71, 72, 85, 86 }, &.{ .arm_fp16, .arm_bf16, .arm_sme, .arm_sme2, .arm_sme2p1, .arm_sme_f64f64, .arm_sme_i16i64 } },
        // Streaming mode's whole instruction set needs SVE2.
        .{ &.{ 67, 68, 70, 88 }, &.{ .arm_fp16, .arm_bf16, .arm_sme } },
    };
    for (cases) |case| try std.testing.expect(decode.windows(Numbers{ .present = case[0] }).eql(.initMany(case[1])));
}

/// asm/hwprobe.h: `RISCV_HWPROBE_IMA_V` and `RISCV_HWPROBE_EXT_*`, bits of KEY_IMA_EXT_0.
const riscv_bits = [_]struct { Feature, u6 }{
    .{ .riscv_v, 2 },       .{ .riscv_zba, 3 },    .{ .riscv_zbb, 4 },     .{ .riscv_zbs, 5 },     .{ .riscv_zbc, 7 },
    .{ .riscv_zbkb, 8 },    .{ .riscv_zbkc, 9 },   .{ .riscv_zbkx, 10 },   .{ .riscv_zknd, 11 },   .{ .riscv_zkne, 12 },
    .{ .riscv_zknh, 13 },   .{ .riscv_zksed, 14 }, .{ .riscv_zksh, 15 },   .{ .riscv_zvbb, 17 },   .{ .riscv_zvbc, 18 },
    .{ .riscv_zvkb, 19 },   .{ .riscv_zvkg, 20 },  .{ .riscv_zvkned, 21 }, .{ .riscv_zvknha, 22 }, .{ .riscv_zvknhb, 23 },
    .{ .riscv_zvksed, 24 }, .{ .riscv_zvksh, 25 }, .{ .riscv_zfh, 27 },    .{ .riscv_zfhmin, 28 }, .{ .riscv_zvfh, 30 },
    .{ .riscv_zfa, 32 },    .{ .riscv_zacas, 34 }, .{ .riscv_zicond, 35 },
};

test "each riscv_hwprobe bit is its feature's, and vectors are had only where this process may use them" {
    // asm/hwcap.h for riscv: COMPAT_HWCAP_ISA_V.
    const v_allowed: u64 = 1 << 21;
    var word: u64 = 0;
    for (riscv_bits) |row| word |= mask(&.{row[1]});
    const every = archSet(table.riscv);
    try std.testing.expect(decode.riscv(.{ .ima_ext_0 = word, .hwcap = v_allowed }).eql(every));
    for (riscv_bits) |row| {
        const had = decode.riscv(.{ .ima_ext_0 = word & ~mask(&.{row[1]}), .hwcap = v_allowed });
        try std.testing.expect(had.eql(every.differenceWith(table.dependents(.initOne(row[0])))));
    }
    const kept_off = decode.riscv(.{ .ima_ext_0 = word, .hwcap = ~v_allowed });
    try std.testing.expect(kept_off.eql(every.differenceWith(table.dependents(.initOne(.riscv_v)))));
    // AT_HWCAP's V alone says nothing of the version.
    try std.testing.expect(decode.riscv(.{ .hwcap = v_allowed }).eql(.empty));
}

/// What a module built with `row.target` may be compiled to, by the compiler's own table, must be
/// in what the row needs: `rows` of one architecture, its features and their dependencies.
fn needsWhatTheCompilerMayUse(comptime Lib: type, comptime rows: anytype) !void {
    for (rows) |row| {
        var built = Lib.featureSet(row.target);
        built.populateDependencies(&Lib.all_features);
        const with = closure(row.feature);
        // A target built for the feature guarantees what it needs too.
        for (rows) |other| {
            if (with.contains(other.feature)) try std.testing.expect(built.isSuperSetOf(Lib.featureSet(other.target)));
            if (!built.isSuperSetOf(Lib.featureSet(other.target))) continue;
            // Two features the compiler has one name for: either stands for it.
            var had = false;
            for (rows) |same| {
                if (Lib.featureSet(same.target).eql(Lib.featureSet(other.target)) and with.contains(same.feature)) had = true;
            }
            if (!had) std.log.err("{t} is built with what {t} is, and does not need it", .{ row.feature, other.feature });
            try std.testing.expect(had);
        }
    }
}

test "a feature needs whatever else a module built with it may be compiled to" {
    try needsWhatTheCompilerMayUse(std.Target.x86, table.x86);
    try needsWhatTheCompilerMayUse(std.Target.aarch64, table.arm);
    try needsWhatTheCompilerMayUse(std.Target.riscv, table.riscv);
}

test "a level needs every listed feature the compiler's own level has, and is built with no more than that" {
    const Lib = std.Target.x86;
    for (table.x86) |row| {
        const level = switch (row.feature) {
            .x86_v2 => Lib.cpu.x86_64_v2,
            .x86_v3 => Lib.cpu.x86_64_v3,
            .x86_v4 => Lib.cpu.x86_64_v4,
            else => continue,
        };
        var whole_level = level.features;
        whole_level.populateDependencies(&Lib.all_features);
        // A module may be built for the level by name: every listed feature it has is needed.
        const with = closure(row.feature);
        for (table.x86) |other| {
            if (whole_level.isSuperSetOf(Lib.featureSet(other.target))) try std.testing.expect(with.contains(other.feature));
        }
        try std.testing.expect(whole_level.isSuperSetOf(Lib.featureSet(row.target)));
    }
}

/// Whether `feature` is had, worked out from the second tables: its bit, its state, and all it
/// needs.
fn wanted(made: *Made, feature: Feature) bool {
    for (table.needs(feature)) |need| {
        if (!wanted(made, need)) return false;
    }
    const saved = if (made.leaf1[2] & (1 << 27) != 0) made.saved else 0;
    switch (feature) {
        .x86_avx => if (saved & 0x6 != 0x6) return false,
        .x86_avx512f => if (saved & 0xe6 != 0xe6) return false,
        .x86_amx_tile => if (saved & 0x60000 != 0x60000) return false,
        else => {},
    }
    for (x86_bits) |bit| {
        if (bit.feature != feature) continue;
        if (bit.leaf == 7 and (made.highest < 7 or bit.subleaf > made.leaf7[0][0])) return false;
        return (made.word(bit.leaf, bit.subleaf, bit.register).* >> bit.at) & 1 != 0;
    }
    return grouped(feature);
}

/// Every x86-64 and AArch64 feature by name: each is had by some case of the property below.
const every_name: [table.x86.len + table.arm.len][]const u8 = blk: {
    @setEvalBranchQuota(10_000);
    var names: [table.x86.len + table.arm.len][]const u8 = undefined;
    for (table.x86, names[0..table.x86.len]) |row, *name| name.* = @tagName(row.feature);
    for (table.arm, names[table.x86.len..]) |row, *name| name.* = @tagName(row.feature);
    break :blk names;
};

/// A word with every bit set but one in eight, so that what needs thirty bits is had too, or with
/// each bit as likely as not.
fn drawn(s: *shakedown.Source, comptime T: type, full: bool) T {
    const any = shakedown.gen.int(s, T);
    if (!full) return any;
    const second = shakedown.gen.int(s, T);
    return any | second | shakedown.gen.int(s, T);
}

test "fuzz: CPUID's and AT_HWCAP's words decode as the README's table says, on any words" {
    const Property = struct {
        fn decodesAsTheTable(_: void, case: *shakedown.Case) !void {
            const s = case.source;
            const full = shakedown.gen.boolean(s);
            var made: Made = .{
                .highest = if (full) 7 else shakedown.gen.intRange(s, u32, 1, 0x20),
                .leaf1 = .{ 0, 0, drawn(s, u32, full), 0 },
                .extended1 = .{ 0, 0, drawn(s, u32, full), 0 },
                .saved = drawn(s, u32, full),
            };
            made.leaf7[0] = .{ if (full) 1 else shakedown.gen.intRange(s, u32, 0, 1), drawn(s, u32, full), drawn(s, u32, full), drawn(s, u32, full) };
            made.leaf7[1] = .{ drawn(s, u32, full), 0, 0, drawn(s, u32, full) };
            const x86 = made.features();
            for (table.x86) |row| try std.testing.expectEqual(wanted(&made, row.feature), x86.contains(row.feature));

            const first = drawn(s, u64, full);
            const second = drawn(s, u64, full);
            const arm = decode.hwcap(first, second);
            for (arm_bits) |row| {
                var want = first & mask(row.hwcap) == mask(row.hwcap) and second & mask(row.hwcap2) == mask(row.hwcap2);
                for (table.needs(row.feature)) |need| want = want and arm.contains(need);
                try std.testing.expectEqual(want, arm.contains(row.feature));
            }
            // Nothing the words' own architecture does not have.
            try std.testing.expect(archSet(table.x86).supersetOf(x86));
            try std.testing.expect(archSet(table.arm).supersetOf(arm));
            const both = x86.unionWith(arm);
            var had = both.iterator();
            while (had.next()) |feature| case.reached(@tagName(feature));
        }
    };
    try shakedown.check(std.testing.allocator, {}, Property.decodesAsTheTable, .{ .cases = 5000, .seed = 0x1ad4, .reach = &every_name });
}
