//! Which processor this is and what caches it has: beside the features, for a choice between two
//! kernels that both run, a block size, or a report. Neither says what the processor can execute:
//! that is `has`'s alone.
//!
//! Each is asked when called and kept by the caller, and each part a system cannot answer is
//! null, empty or `unknown`. On a processor with cores of several kinds the answer is of one of
//! them, named at each function.
const std = @import("std");
const builtin = @import("builtin");
const aegis = @import("aegis");
const decode = @import("decode.zig");
const system = @import("system.zig");

const os = builtin.target.os.tag;
const Bytes = aegis.units.Bytes(u64);

/// Which processor this is, as its maker numbers it, and the name it is sold under.
pub const Processor = struct {
    /// The maker's numbers.
    identity: Identity = .unknown,
    /// The name's bytes and how many: read by `name`.
    text: [64]u8 = @splat(0),
    text_len: u8 = 0,

    /// The name the processor is sold under ("Apple M3 Max", "AMD EPYC 9654 96-Core Processor"),
    /// printable ASCII; empty where the system has none, as Linux and the BSDs have none on
    /// AArch64 and RISC-V. For people to read: the numbers are what a program compares.
    pub fn name(self: *const Processor) []const u8 {
        return self.text[0..@min(self.text_len, self.text.len)];
    }

    /// Takes the printable text at the start of `source`, without the spaces around it.
    fn setName(self: *Processor, source: []const u8) void {
        var end: usize = 0;
        while (end < source.len and std.ascii.isPrint(source[end])) end += 1;
        const trimmed = std.mem.trim(u8, source[0..end], " ");
        const len = @min(trimmed.len, self.text.len);
        @memcpy(self.text[0..len], trimmed[0..len]);
        self.text_len = @intCast(len); // safe: at most the 64 bytes there are
    }
};

/// A processor's own numbers, as its architecture gives them.
pub const Identity = union(enum) {
    /// The system does not say, or ladar does not ask it.
    unknown,
    /// CPUID's.
    x86: X86,
    /// MIDR_EL1's, where the system lets a program read it: Linux, the BSDs that do, Windows.
    arm: Arm,
    /// Darwin's on Apple silicon.
    apple: Apple,
    /// Linux's riscv_hwprobe's.
    riscv: Riscv,

    /// An x86-64 processor: SDM volume 2A, CPUID, leaves 00H and 01H.
    pub const X86 = struct {
        /// The maker in CPUID's own spelling: "GenuineIntel", "AuthenticAMD".
        vendor: [12]u8,
        /// DisplayFamily: the family with the extended family added where the manual adds it.
        family: u16,
        /// DisplayModel: the model with the extended model above it where the manual puts it.
        model: u8,
        stepping: u8,
    };

    /// An AArch64 core: Arm ARM, MIDR_EL1.
    pub const Arm = struct {
        /// Who designed it: 0x41 Arm, 0x51 Qualcomm, 0x61 Apple, 0xc0 Ampere.
        implementer: u8,
        /// Which of the implementer's: 0xd40 of Arm's is Neoverse V1.
        part: u16,
        variant: u8,
        revision: u8,
    };

    /// An Apple processor: `hw.cpufamily` and `hw.cpusubfamily`, whose families mach/machine.h
    /// names (CPUFAMILY_ARM_FIRESTORM_ICESTORM).
    pub const Apple = struct {
        family: u32,
        subfamily: u32,
    };

    /// A RISC-V hart: the registers mvendorid, marchid and mimpid, all ones where the harts
    /// differ.
    pub const Riscv = struct {
        vendor: u64,
        architecture: u64,
        implementation: u64,
    };
};

/// Which processor this is. On x86-64 and on AArch64 Linux and BSD, the core the call runs on; on
/// Windows on AArch64, processor 0; on Darwin and RISC-V, one answer for all of them.
pub fn processor() Processor {
    var found: Processor = .{};
    switch (builtin.target.cpu.arch) {
        .x86_64 => return x86Processor(system),
        .aarch64 => if (comptime os.isDarwin()) {
            if (system.sysctlInteger("hw.cpufamily")) |family| found.identity = .{
                .apple = .{
                    .family = @truncate(family), // safe: the sysctl is 32 bits
                    .subfamily = @truncate(system.sysctlInteger("hw.cpusubfamily") orelse 0), // safe: the sysctl is 32 bits
                },
            };
            var text: [128]u8 = undefined;
            found.setName(system.sysctlText("machdep.cpu.brand_string", &text));
        } else if (comptime os == .windows) {
            if (system.registryMidr()) |midr| found.identity = .{ .arm = armCore(midr) };
            var wide: [128]u16 = undefined;
            var text: [128]u8 = undefined;
            const name = system.registryName(&wide);
            // A unit past ASCII becomes a zero, where the name ends.
            for (name, text[0..name.len]) |unit, *byte| byte.* = std.math.cast(u7, unit) orelse 0;
            found.setName(text[0..name.len]);
        } else if (comptime system.has_hwcap) {
            if (system.midr()) |midr| found.identity = .{ .arm = armCore(midr) };
        },
        .riscv64 => if (comptime os == .linux) {
            // RISCV_HWPROBE_KEY_MVENDORID, MARCHID and MIMPID (asm/hwprobe.h).
            const ids = system.hwprobe(3, .{ 0, 1, 2 });
            if (ids[0]) |vendor| found.identity = .{ .riscv = .{ .vendor = vendor, .architecture = ids[1] orelse 0, .implementation = ids[2] orelse 0 } };
        },
        else => {},
    }
    return found;
}

/// MIDR_EL1's fields: implementer in bits 31 to 24, variant 23 to 20, part 15 to 4, revision 3 to 0.
pub fn armCore(midr: u64) Identity.Arm {
    return .{
        // safe: each keeps the low bits its field has
        .implementer = @truncate(midr >> 24),
        .variant = @as(u4, @truncate(midr >> 20)), // safe: the field's four bits
        .part = @as(u12, @truncate(midr >> 4)), // safe: the field's twelve bits
        .revision = @as(u4, @truncate(midr)), // safe: the field's four bits
    };
}

/// The processor CPUID describes, asked through `source`.
pub fn x86Processor(source: anytype) Processor {
    const leaf0 = source.cpuid(0, 0);
    const signature = source.cpuid(1, 0)[0];
    var vendor: [12]u8 = undefined;
    // The maker's name is EBX, EDX, ECX, in that order.
    for ([_]u32{ leaf0[1], leaf0[3], leaf0[2] }, 0..) |word, at| std.mem.writeInt(u32, vendor[4 * at ..][0..4], word, .little);
    const family: u16 = @as(u4, @truncate(signature >> 8)); // safe: the field's four bits
    const model: u8 = @as(u4, @truncate(signature >> 4)); // safe: the field's four bits
    const extended_family: u16 = @as(u8, @truncate(signature >> 20)); // safe: the field's eight bits
    const extended_model: u8 = @as(u4, @truncate(signature >> 16)); // safe: the field's four bits
    var found: Processor = .{
        .identity = .{
            .x86 = .{
                .vendor = vendor,
                .family = if (family == 0xf) family + extended_family else family,
                .model = if (family == 0x6 or family == 0xf) (extended_model << 4) | model else model,
                .stepping = @as(u4, @truncate(signature)), // safe: the field's four bits
            },
        },
    };
    // Leaves 8000_0002H to 8000_0004H are the name, 16 bytes each, ended by a zero.
    if (decode.highestExtended(source) >= 0x8000_0004) {
        var text: [48]u8 = undefined;
        for (0..3) |part| {
            const leaf = source.cpuid(0x8000_0002 + @as(u32, @intCast(part)), 0); // safe: below 3
            for (leaf, 0..) |word, at| std.mem.writeInt(u32, text[(16 * part) + (4 * at) ..][0..4], word, .little);
        }
        found.setName(&text);
    }
    return found;
}

/// One cache.
pub const Cache = struct {
    /// 1 for the nearest the core.
    level: u8,
    kind: Kind,
    size: Bytes,
    /// How much moves between the cache and the next at once, what two threads' data is kept
    /// apart by; null where the system does not say.
    line: ?Bytes = null,
    /// How many places a line may be kept in; null where the system does not say.
    ways: ?u32 = null,

    /// What a cache holds.
    pub const Kind = enum { data, instruction, unified };
};

/// The caches of a processor, as many as `slice` gives: none where the system does not say.
pub const Caches = struct {
    items: [max]Cache = undefined,
    len: u8 = 0,

    /// More than any processor has levels and kinds for.
    pub const max = 8;

    /// Every cache there is an answer for, in the system's order.
    pub fn slice(self: *const Caches) []const Cache {
        return self.items[0..@min(self.len, max)];
    }

    /// The cache that holds data at `level`, its own or one shared with instructions; null where
    /// there is none or it is not known.
    pub fn data(self: *const Caches, level: u8) ?Cache {
        for (self.slice()) |cache| {
            if (cache.level == level and cache.kind != .instruction) return cache;
        }
        return null;
    }

    fn add(self: *Caches, cache: Cache) void {
        if (self.len >= max) return;
        self.items[self.len] = cache;
        self.len += 1;
    }
};

/// The caches of the core the call runs on, on x86-64; of processor 0, on Linux and Windows
/// elsewhere; of the fastest kind of core, on Apple silicon. Not known on a BSD on AArch64. `io`
/// reads Linux's files of them, on AArch64 and RISC-V; no other system is asked through it.
pub fn caches(io: std.Io) std.Io.Cancelable!Caches {
    if (comptime builtin.target.cpu.arch == .x86_64) return x86Caches(system);
    if (comptime os.isDarwin()) return darwinCaches(system);
    if (comptime os == .windows) {
        // A thread's group is at most 64 processors, of a core, three caches and a few records of
        // the whole each.
        var records: [512]system.LogicalRecord = undefined;
        return windowsCaches(system.logicalRecords(&records));
    }
    var found: Caches = .{};
    if (comptime os == .linux) {
        inline for (0..Caches.max) |at| {
            if (try linuxCache(io, std.fmt.comptimePrint("/sys/devices/system/cpu/cpu0/cache/index{d}/", .{at}))) |cache| found.add(cache);
        }
    }
    return found;
}

/// The caches CPUID lists: leaf 04H, and on AMD's processors leaf 8000_001DH, of the same form,
/// where leaf 8000_0001H's ECX says it is there (bit 22, TopologyExtensions; APM volume 3,
/// appendix E.4.15). SDM volume 2A, CPUID, leaf 04H.
pub fn x86Caches(source: anytype) Caches {
    var found: Caches = .{};
    const extended = decode.highestExtended(source);
    const leaf: u32 = if (extended >= 0x8000_001d and source.cpuid(0x8000_0001, 0)[2] & (1 << 22) != 0)
        0x8000_001d
    else if (source.cpuid(0, 0)[0] >= 4)
        4
    else
        return found;
    for (0..Caches.max) |at| {
        const words = source.cpuid(leaf, @intCast(at)); // safe: below 8
        const kind: Cache.Kind = switch (@as(u5, @truncate(words[0]))) { // safe: the field's five bits
            0 => break,
            1 => .data,
            2 => .instruction,
            3 => .unified,
            else => continue,
        };
        // Each count is kept less one.
        const line: u64 = @as(u64, @as(u12, @truncate(words[1]))) + 1; // safe: the field's twelve bits
        const partitions: u64 = @as(u64, @as(u10, @truncate(words[1] >> 12))) + 1; // safe: the field's ten bits
        const ways: u32 = @as(u32, @as(u10, @truncate(words[1] >> 22))) + 1; // safe: the field's ten bits
        const sets: u64 = @as(u64, words[2]) + 1;
        // Only words no processor gives make more than 64 bits hold.
        // glint-ignore: Z026 -- a size past 64 bits is no cache's, and leaves it unknown
        const size = sized(line, partitions, ways, sets) catch continue;
        found.add(.{
            .level = @as(u3, @truncate(words[0] >> 5)), // safe: the field's three bits
            .kind = kind,
            .size = size,
            .line = .fromRaw(line),
            .ways = ways,
        });
    }
    return found;
}

fn sized(line: u64, partitions: u64, ways: u64, sets: u64) Bytes.MulError!Bytes {
    return (try (try Bytes.fromRaw(line).mul(partitions)).mul(ways)).mul(sets);
}

/// The caches Darwin's sysctls give on Apple silicon, of `hw.perflevel0`, the fastest cores, asked
/// through `source`: `sysctlInteger(name)` is the sysctl `name`, or null.
pub fn darwinCaches(source: anytype) Caches {
    var found: Caches = .{};
    const line: ?Bytes = if (source.sysctlInteger("hw.cachelinesize")) |bytes| .fromRaw(bytes) else null;
    const names = [_]struct { [:0]const u8, u8, Cache.Kind }{
        .{ "hw.perflevel0.l1dcachesize", 1, .data },
        .{ "hw.perflevel0.l1icachesize", 1, .instruction },
        .{ "hw.perflevel0.l2cachesize", 2, .unified },
        .{ "hw.perflevel0.l3cachesize", 3, .unified },
    };
    for (names) |name| {
        const size = source.sysctlInteger(name[0]) orelse continue;
        if (size != 0) found.add(.{ .level = name[1], .kind = name[2], .size = .fromRaw(size), .line = line });
    }
    return found;
}

/// The caches Windows' records give for processor 0 of the group.
pub fn windowsCaches(records: []const system.LogicalRecord) Caches {
    var found: Caches = .{};
    for (records) |record| {
        if (record.relationship != system.LogicalRecord.relation_cache or record.processors & 1 == 0) continue;
        const cache = record.cache.descriptor;
        // PROCESSOR_CACHE_TYPE (winnt.h).
        const kind: Cache.Kind = switch (cache.kind) {
            0 => .unified,
            1 => .instruction,
            2 => .data,
            else => continue,
        };
        // 0xff ways is CACHE_FULLY_ASSOCIATIVE: as many as there are lines, which is not said here.
        found.add(.{
            .level = cache.level,
            .kind = kind,
            .size = .fromRaw(cache.size),
            .line = if (cache.line == 0) null else .fromRaw(cache.line),
            .ways = if (cache.ways == 0 or cache.ways == 0xff) null else cache.ways,
        });
    }
    return found;
}

/// The cache Linux's sysfs folder `folder` describes (Documentation/ABI/testing/
/// sysfs-devices-system-cpu), or null where there is none or its level, kind or size is not said.
fn linuxCache(io: std.Io, comptime folder: []const u8) std.Io.Cancelable!?Cache {
    var buffer: [32]u8 = undefined;
    const level = number(try system.cacheFile(io, folder ++ "level", &buffer)) orelse return null;
    const kind = kindNamed(try system.cacheFile(io, folder ++ "type", &buffer)) orelse return null;
    const size = sizeNamed(try system.cacheFile(io, folder ++ "size", &buffer)) orelse return null;
    const line = number(try system.cacheFile(io, folder ++ "coherency_line_size", &buffer)) orelse 0;
    const ways = number(try system.cacheFile(io, folder ++ "ways_of_associativity", &buffer)) orelse 0;
    return .{
        .level = std.math.cast(u8, level) orelse return null,
        .kind = kind,
        .size = size,
        .line = if (line == 0) null else .fromRaw(line),
        .ways = if (ways == 0) null else ways,
    };
}

/// The number a sysfs file holds, a line of decimal digits.
pub fn number(text: ?[]const u8) ?u32 {
    const line = std.mem.trimEnd(u8, text orelse return null, "\n");
    // glint-ignore: Z026 -- a file that holds no number says nothing
    return std.fmt.parseUnsigned(u32, line, 10) catch null;
}

/// The kind a sysfs file names.
pub fn kindNamed(text: ?[]const u8) ?Cache.Kind {
    const line = std.mem.trimEnd(u8, text orelse return null, "\n");
    if (std.mem.eql(u8, line, "Data")) return .data;
    if (std.mem.eql(u8, line, "Instruction")) return .instruction;
    return if (std.mem.eql(u8, line, "Unified")) .unified else null;
}

/// The size a sysfs file holds, in KiB with a `K` behind it.
pub fn sizeNamed(text: ?[]const u8) ?Bytes {
    const line = std.mem.trimEnd(u8, text orelse return null, "\n");
    const digits = std.mem.cutSuffix(u8, line, "K") orelse return null;
    const kibibytes = number(digits) orelse return null;
    return if (kibibytes == 0) null else .fromRaw(@as(u64, kibibytes) * 1024);
}
