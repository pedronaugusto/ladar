//! The processor's numbers, name and caches read from words worked out from the manuals, and what
//! this machine answers.
const std = @import("std");
const builtin = @import("builtin");
const model = @import("processor.zig");
const shakedown = @import("shakedown");
const system = @import("system.zig");
const Cache = model.Cache;

/// A processor that answers the leaves in `leaves`, and stops a test that asks for one past the
/// highest it gives.
const Leaves = struct {
    highest: u32 = 4,
    highest_extended: u32 = 0x8000_0004,
    vendor: [3]u32 = .{ 0x756e_6547, 0x4965_6e69, 0x6c65_746e },
    signature: u32 = 0,
    extended_ecx: u32 = 0,
    name: [12]u32 = @splat(0),
    caches: []const [4]u32 = &.{},

    pub fn cpuid(self: *const Leaves, leaf: u32, subleaf: u32) [4]u32 {
        if (leaf < 0x8000_0000 and leaf > self.highest) @panic("a leaf past the highest was asked for");
        if (leaf > 0x8000_0000 and leaf > self.highest_extended) @panic("an extended leaf past the highest was asked for");
        return switch (leaf) {
            // The maker's name is EBX, EDX, ECX.
            0 => .{ self.highest, self.vendor[0], self.vendor[2], self.vendor[1] },
            1 => .{ self.signature, 0, 0, 0 },
            4, 0x8000_001d => if (subleaf < self.caches.len) self.caches[subleaf] else @splat(0),
            0x8000_0000 => .{ self.highest_extended, 0, 0, 0 },
            0x8000_0001 => .{ 0, 0, self.extended_ecx, 0 },
            0x8000_0002...0x8000_0004 => self.name[4 * (leaf - 0x8000_0002) ..][0..4].*,
            else => @splat(0),
        };
    }

    fn named(self: *Leaves, text: []const u8) void {
        var bytes: [48]u8 = @splat(0);
        @memcpy(bytes[0..text.len], text);
        for (&self.name, 0..) |*word, at| word.* = std.mem.readInt(u32, bytes[4 * at ..][0..4], .little);
    }
};

test "an x86-64 processor's family and model are put together as the manual says" {
    const cases = [_]struct { signature: u32, family: u16, model: u8, stepping: u8 }{
        // Family 6: the extended model counts, the extended family does not.
        .{ .signature = 0x0008_06f8, .family = 6, .model = 0x8f, .stepping = 8 },
        .{ .signature = 0x0ff0_0681, .family = 6, .model = 0x08, .stepping = 1 },
        // Family 15: both count.
        .{ .signature = 0x00a1_0f11, .family = 0x19, .model = 0x11, .stepping = 1 },
        .{ .signature = 0x0ff0_0f00, .family = 0x10e, .model = 0, .stepping = 0 },
        // Any other: neither.
        .{ .signature = 0x0aa5_0523, .family = 5, .model = 2, .stepping = 3 },
    };
    for (cases) |case| {
        const made: Leaves = .{ .signature = case.signature };
        const found = model.x86Processor(&made).identity.x86;
        try std.testing.expectEqualStrings("GenuineIntel", &found.vendor);
        try std.testing.expectEqual(case.family, found.family);
        try std.testing.expectEqual(case.model, found.model);
        try std.testing.expectEqual(case.stepping, found.stepping);
    }
}

test "the name is CPUID's text without the spaces around it, up to its zero, and empty where there is none" {
    var made: Leaves = .{};
    made.named("       Intel(R) Xeon(R) Platinum 8480+");
    try std.testing.expectEqualStrings("Intel(R) Xeon(R) Platinum 8480+", model.x86Processor(&made).name());
    // All 48 bytes, with no zero.
    made.named("AMD Engineering Sample 100-000000897-03 with 48c");
    try std.testing.expectEqualStrings("AMD Engineering Sample 100-000000897-03 with 48c", model.x86Processor(&made).name());
    // Nothing a terminal would act on.
    made.named("CPU\x1b[31m red");
    try std.testing.expectEqualStrings("CPU", model.x86Processor(&made).name());
    made.highest_extended = 0x8000_0003;
    try std.testing.expectEqualStrings("", model.x86Processor(&made).name());
}

test "MIDR_EL1's fields are where the Arm manual puts them" {
    // Arm Neoverse V1, r1p1.
    try std.testing.expectEqual(model.Identity.Arm{ .implementer = 0x41, .variant = 1, .part = 0xd40, .revision = 1 }, model.armCore(0x411f_d401));
    // The upper word is reserved.
    try std.testing.expectEqual(model.Identity.Arm{ .implementer = 0x51, .variant = 0xf, .part = 0xfff, .revision = 0 }, model.armCore(0xffff_ffff_51ff_fff0));
}

fn expectCache(cache: Cache, level: u8, kind: Cache.Kind, size: u64, line: ?u64, ways: ?u32) !void {
    try std.testing.expectEqual(level, cache.level);
    try std.testing.expectEqual(kind, cache.kind);
    try std.testing.expectEqual(size, cache.size.raw());
    try std.testing.expectEqual(line, if (cache.line) |bytes| bytes.raw() else null);
    try std.testing.expectEqual(ways, cache.ways);
}

/// Leaf 4's words for a cache: each count is kept less one (SDM volume 2A, CPUID, leaf 04H).
fn leaf4(kind: u32, level: u32, line: u32, partitions: u32, ways: u32, sets: u32) [4]u32 {
    return .{ kind | (level << 5), (line - 1) | ((partitions - 1) << 12) | ((ways - 1) << 22), sets - 1, 0 };
}

test "CPUID's caches are its ways, partitions, line and sets multiplied" {
    const list = [_][4]u32{
        leaf4(1, 1, 64, 1, 12, 64),
        leaf4(2, 1, 64, 1, 8, 64),
        // A kind the manual reserves is passed over.
        leaf4(9, 1, 64, 1, 8, 64),
        leaf4(3, 2, 64, 1, 16, 2048),
        leaf4(3, 3, 64, 2, 15, 57344),
        // The largest words there are make 2^64 bytes, one more than the type holds: passed over.
        .{ 3 | (4 << 5), 0xffff_ffff, 0xffff_ffff, 0 },
        .{ 3 | (4 << 5), 0xffff_ffff, 0xffff_fffe, 0 },
    };
    var made: Leaves = .{ .caches = &list };
    const found = model.x86Caches(&made);
    const all = found.slice();
    try std.testing.expectEqual(5, all.len);
    try expectCache(all[0], 1, .data, 48 * 1024, 64, 12);
    try expectCache(all[1], 1, .instruction, 32 * 1024, 64, 8);
    try expectCache(all[2], 2, .unified, 2 * 1024 * 1024, 64, 16);
    try expectCache(all[3], 3, .unified, 2 * 64 * 15 * 57344, 64, 15);
    try expectCache(all[4], 4, .unified, 0xffff_ffff_0000_0000, 4096, 1024);
    try expectCache(found.data(1).?, 1, .data, 48 * 1024, 64, 12);
    try std.testing.expectEqual(null, found.data(5));
}

test "AMD's leaf is read where the processor says it is there, Intel's where it has one, else nothing" {
    const list = [_][4]u32{leaf4(1, 1, 64, 1, 8, 64)};
    var made: Leaves = .{ .highest = 1, .highest_extended = 0x8000_001d, .extended_ecx = 1 << 22, .caches = &list };
    try std.testing.expectEqual(1, model.x86Caches(&made).slice().len);
    // The leaf's number is within the highest, and the bit is clear.
    made.extended_ecx = ~@as(u32, 1 << 22);
    try std.testing.expectEqual(0, model.x86Caches(&made).slice().len);
    made = .{ .highest = 3, .highest_extended = 0, .extended_ecx = 1 << 22, .caches = &list };
    try std.testing.expectEqual(0, model.x86Caches(&made).slice().len);
    made.highest = 4;
    try std.testing.expectEqual(1, model.x86Caches(&made).slice().len);
}

test "a processor that lists caches without end gives the first eight" {
    const list: [20][4]u32 = @splat(leaf4(3, 2, 64, 1, 8, 64));
    const made: Leaves = .{ .caches = &list };
    try std.testing.expectEqual(model.Caches.max, model.x86Caches(&made).slice().len);
}

/// Darwin's sysctls by name.
const Sysctls = struct {
    values: []const struct { []const u8, u64 },
    pub fn sysctlInteger(self: Sysctls, name: [:0]const u8) ?u64 {
        for (self.values) |value| {
            if (std.mem.eql(u8, value[0], name)) return value[1];
        }
        return null;
    }
};

test "Darwin's caches are the fastest cores', and one it does not name or gives as nothing is left out" {
    const found = model.darwinCaches(Sysctls{ .values = &.{
        .{ "hw.cachelinesize", 128 },
        .{ "hw.perflevel0.l1dcachesize", 131072 },
        .{ "hw.perflevel0.l1icachesize", 196608 },
        .{ "hw.perflevel0.l2cachesize", 16777216 },
        .{ "hw.perflevel0.l3cachesize", 0 },
        .{ "hw.perflevel1.l1dcachesize", 65536 },
    } });
    const all = found.slice();
    try std.testing.expectEqual(3, all.len);
    try expectCache(all[0], 1, .data, 128 * 1024, 128, null);
    try expectCache(all[1], 1, .instruction, 192 * 1024, 128, null);
    try expectCache(all[2], 2, .unified, 16 * 1024 * 1024, 128, null);
    try std.testing.expectEqual(0, model.darwinCaches(Sysctls{ .values = &.{} }).slice().len);
}

test "Windows' caches are processor 0's records of caches" {
    const Record = system.LogicalRecord;
    const records = [_]Record{
        // A core, whose record holds no cache.
        .{ .processors = 0b11, .relationship = 0, .cache = .{ .reserved = @splat(0xffff_ffff_ffff_ffff) } },
        .{ .processors = 0b11, .relationship = Record.relation_cache, .cache = .{ .descriptor = .{ .level = 1, .ways = 8, .line = 64, .size = 32768, .kind = 2 } } },
        .{ .processors = 0b11, .relationship = Record.relation_cache, .cache = .{ .descriptor = .{ .level = 1, .ways = 4, .line = 64, .size = 65536, .kind = 1 } } },
        // Another core's.
        .{ .processors = 0b1100, .relationship = Record.relation_cache, .cache = .{ .descriptor = .{ .level = 1, .ways = 8, .line = 64, .size = 49152, .kind = 2 } } },
        // A trace cache, and a kind not yet named.
        .{ .processors = 0b11, .relationship = Record.relation_cache, .cache = .{ .descriptor = .{ .level = 1, .ways = 8, .line = 64, .size = 12288, .kind = 3 } } },
        .{ .processors = 0b11, .relationship = Record.relation_cache, .cache = .{ .descriptor = .{ .level = 3, .ways = 0xff, .line = 0, .size = 8388608, .kind = 0 } } },
    };
    const all = model.windowsCaches(&records);
    try std.testing.expectEqual(3, all.slice().len);
    try expectCache(all.slice()[0], 1, .data, 32768, 64, 8);
    try expectCache(all.slice()[1], 1, .instruction, 65536, 64, 4);
    try expectCache(all.slice()[2], 3, .unified, 8388608, null, null);
}

test "sysfs's files are read as the kernel writes them, and anything else says nothing" {
    try std.testing.expectEqual(2, model.number("2\n"));
    try std.testing.expectEqual(64, model.number("64"));
    try std.testing.expectEqual(Cache.Kind.data, model.kindNamed("Data\n"));
    try std.testing.expectEqual(Cache.Kind.instruction, model.kindNamed("Instruction\n"));
    try std.testing.expectEqual(Cache.Kind.unified, model.kindNamed("Unified\n"));
    try std.testing.expectEqual(32768, model.sizeNamed("32K\n").?.raw());
    // The largest number the reader takes, in KiB, still fits.
    try std.testing.expectEqual(4294967295 * 1024, model.sizeNamed("4294967295K\n").?.raw());
    for ([_]?[]const u8{ null, "", "\n", "-1\n", "4294967296\n", "0x40\n", "64 bytes" }) |text| try std.testing.expectEqual(null, model.number(text));
    for ([_]?[]const u8{ null, "", "\n", "data\n", "Dat" }) |text| try std.testing.expectEqual(null, model.kindNamed(text));
    for ([_]?[]const u8{ null, "", "K", "0K\n", "32\n", "32M\n", "4294967296K\n" }) |text| try std.testing.expectEqual(null, model.sizeNamed(text));
}

test "this processor has a number, a name where its system gives one, and caches that make sense" {
    const this = model.processor();
    switch (builtin.target.cpu.arch) {
        .x86_64 => try std.testing.expect(this.identity == .x86),
        .aarch64 => if (builtin.target.os.tag == .macos) {
            try std.testing.expect(this.identity == .apple);
            try std.testing.expect(std.mem.startsWith(u8, this.name(), "Apple"));
        },
        else => {},
    }
    for (this.name()) |byte| try std.testing.expect(std.ascii.isPrint(byte));

    const found = try model.caches(std.testing.io);
    for (found.slice()) |cache| {
        try std.testing.expect(cache.level >= 1);
        try std.testing.expect(cache.size.raw() > 0);
        if (cache.line) |line| try std.testing.expect(std.math.isPowerOfTwo(line.raw()));
    }
    // Darwin always says; a virtual machine elsewhere may not.
    if (builtin.target.os.tag == .macos and builtin.target.cpu.arch == .aarch64) try std.testing.expect(found.data(1) != null);
}

test "fuzz: any words for the processor and its caches give an answer, and no more than the words say" {
    const Property = struct {
        fn answers(_: void, case: *shakedown.Case) !void {
            const s = case.source;
            var list: [10][4]u32 = undefined;
            for (&list) |*words| {
                for (words) |*word| word.* = shakedown.gen.int(s, u32);
            }
            var made: Leaves = .{
                .highest = shakedown.gen.intRange(s, u32, 1, 0x20),
                .highest_extended = 0x8000_0000 | shakedown.gen.intRange(s, u32, 0, 0x30),
                .signature = shakedown.gen.int(s, u32),
                .extended_ecx = shakedown.gen.int(s, u32),
                .caches = &list,
            };
            for (&made.name) |*word| word.* = shakedown.gen.int(s, u32);
            const this = model.x86Processor(&made);
            for (this.name()) |byte| try std.testing.expect(std.ascii.isPrint(byte));
            for (model.x86Caches(&made).slice()) |cache| {
                try std.testing.expect(cache.size.raw() >= cache.line.?.raw());
                case.reached("a cache");
            }
            if (this.name().len > 0) case.reached("a name");
        }
    };
    try shakedown.check(std.testing.allocator, {}, Property.answers, .{ .cases = 2000, .seed = 0x1ad5, .reach = &.{ "a cache", "a name" } });
}
