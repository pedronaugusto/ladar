//! The questions ladar asks the processor and the operating system, each one call past std's
//! checked layer: CPUID and XGETBV on x86-64, each system's report of AArch64 and RISC-V features,
//! the leave Linux and Windows give a process to use AMX's tiles, and each system's word on the
//! processor's model and caches. Nothing here decides what a feature is; `decode.zig` and
//! `processor.zig` read the answers. glint's P007 and A009 seam is this file alone (glint.json).
const std = @import("std");
const builtin = @import("builtin");
const linux = std.os.linux;
const windows = std.os.windows;

const os = builtin.target.os.tag;

/// CPUID's four registers (EAX, EBX, ECX, EDX) for `leaf` and `subleaf`. The caller asks only for
/// a leaf at most leaf 0's EAX, the highest the processor defines, or leaf 8000_0000H's.
pub fn cpuid(leaf: u32, subleaf: u32) [4]u32 {
    var eax: u32 = undefined;
    var ebx: u32 = undefined;
    var ecx: u32 = undefined;
    var edx: u32 = undefined;
    // CPUID writes the four registers bound to its outputs and nothing else.
    asm volatile ("cpuid"
        : [eax] "={eax}" (eax),
          [ebx] "={ebx}" (ebx),
          [ecx] "={ecx}" (ecx),
          [edx] "={edx}" (edx),
        : [leaf] "{eax}" (leaf),
          [subleaf] "{ecx}" (subleaf),
    );
    return .{ eax, ebx, ecx, edx };
}

/// XCR0's low word, the register of the state the operating system saves. The caller asks only
/// where CPUID leaf 1 sets OSXSAVE, without which XGETBV faults. Darwin sets the AVX-512 bits only
/// once a thread has used it, and says by `hw.optional.avx512f` that it will: they are put in
/// where it does.
pub fn xcr0() u32 {
    // XGETBV reads ECX and writes EAX and EDX, which it declares.
    const word = asm volatile ("xgetbv"
        : [eax] "={eax}" (-> u32),
        : [ecx] "{ecx}" (@as(u32, 0)),
        : .{ .edx = true });
    if (comptime !os.isDarwin()) return word;
    return if (sysctlFlag("hw.optional.avx512f")) word | 0b1110_0000 else word;
}

/// Whether Darwin's sysctl `name` is an integer that is not zero: false where the name is
/// unknown, as it is for a feature the system predates.
pub fn sysctlFlag(name: [:0]const u8) bool {
    return (sysctlInteger(name) orelse 0) != 0;
}

/// Darwin's sysctl `name`, a 32- or 64-bit integer; null where the name is unknown.
pub fn sysctlInteger(name: [:0]const u8) ?u64 {
    // Little-endian, as every Darwin is: a 32-bit value fills the low half.
    var value: u64 = 0;
    var len: usize = @sizeOf(u64);
    return if (std.c.sysctlbyname(name, &value, &len, null, 0) == 0) value else null;
}

/// Darwin's sysctl `name`, a text, read into `buffer`; empty where the name is unknown or the
/// text is longer.
pub fn sysctlText(name: [:0]const u8, buffer: []u8) []const u8 {
    var len: usize = buffer.len;
    if (std.c.sysctlbyname(name, buffer.ptr, &len, null, 0) != 0) return "";
    return buffer[0..@min(len, buffer.len)];
}

/// Whether the system gives the process its `AT_HWCAP` words here: Linux always, FreeBSD and
/// OpenBSD through a function of libc's.
pub const has_hwcap = switch (os) {
    .linux => true,
    .freebsd, .openbsd => builtin.link_libc,
    else => false,
};

/// The `AT_HWCAP` word from the auxiliary vector the kernel gave the process. On Linux whoever
/// starts the program holds the vector: libc where it is linked, std's own start code where it is
/// not.
pub fn hwcap() usize {
    return auxiliary(std.elf.AT.HWCAP);
}

/// The `AT_HWCAP2` word, as `hwcap`; zero from a kernel that gives none.
pub fn hwcap2() usize {
    return auxiliary(std.elf.AT.HWCAP2);
}

fn auxiliary(comptime kind: comptime_int) usize {
    if (comptime !has_hwcap) @compileError("this system gives a process no AT_HWCAP");
    if (comptime os == .linux) return if (builtin.link_libc) std.c.getauxval(kind) else linux.getauxval(kind);
    var word: usize = 0;
    return if (std.c.elf_aux_info(kind, &word, @sizeOf(usize)) == 0) word else 0;
}

/// Whether Windows reports the processor feature `feature`. The system's own function is asked:
/// std's of the same name reads a table of the first 64 features, and FEAT_SHA3's number is 64.
pub fn processorFeature(feature: windows.PF) bool {
    return kernel32.IsProcessorFeaturePresent(feature).toBool();
}

/// The value Linux's riscv_hwprobe gives for each of `keys`, for every processor that is on; null
/// where the kernel does not know the key, or the call.
pub fn hwprobe(comptime count: usize, keys: [count]i64) [count]?u64 {
    var pairs: [count]linux.riscv_hwprobe = undefined;
    for (&pairs, keys) |*pair, key| pair.* = .{ .key = key, .value = 0 };
    var values: [count]?u64 = @splat(null);
    if (linux.errno(linux.sys_riscv_hwprobe(&pairs, count, 0, null, 0)) != .SUCCESS) return values;
    // A key the kernel does not know comes back as -1.
    for (&values, pairs, keys) |*value, pair, key| {
        if (pair.key == key) value.* = pair.value;
    }
    return values;
}

/// Whether the system gives a process AMX's tiles only when it asks for them.
pub const tiles_on_request = os == .linux or os == .windows;

/// XTILEDATA's number among the states XCR0 names, and so in Linux's and Windows' masks.
const tile_data = 18;

/// Whether this process may use AMX's tiles now: Linux's ARCH_GET_XCOMP_PERM (asm/prctl.h), and
/// Windows' GetThreadEnabledXStateFeatures, false on a Windows without it.
pub fn tilesAllowed() bool {
    const mask: u64 = switch (os) {
        .linux => blk: {
            var allowed: u64 = 0;
            break :blk if (linux.errno(linux.syscall2(.arch_prctl, 0x1022, @intFromPtr(&allowed))) == .SUCCESS) allowed else 0;
        },
        .windows => if (kernel32.find(*const fn () callconv(.winapi) windows.DWORD64, "GetThreadEnabledXStateFeatures")) |enabled| enabled() else 0,
        else => comptime unreachable, // unreachable: tiles_on_request names these two
    };
    return mask & (1 << tile_data) != 0;
}

/// Asks for AMX's tiles for the whole process, and returns whether it may use them: Linux's
/// ARCH_REQ_XCOMP_PERM (asm/prctl.h), refused where a thread's alternate signal stack is too small
/// for the state it adds, and Windows' EnableProcessOptionalXStateFeatures.
pub fn allowTiles() bool {
    switch (os) {
        .linux => if (linux.errno(linux.syscall2(.arch_prctl, 0x1023, tile_data)) != .SUCCESS) return false,
        .windows => {
            const enable = kernel32.find(*const fn (windows.DWORD64) callconv(.winapi) windows.BOOL, "EnableProcessOptionalXStateFeatures") orelse return false;
            if (!enable(1 << tile_data).toBool()) return false;
        },
        else => comptime unreachable, // unreachable: tiles_on_request names these two
    }
    return tilesAllowed();
}

/// MIDR_EL1, the AArch64 processor's own name for itself, of the core this runs on: the kernel
/// answers for the register, and says by `AT_HWCAP`'s CPUID bit (11) that it does. Null where it
/// does not.
pub fn midr() ?u64 {
    if (hwcap() & (1 << 11) == 0) return null;
    // The kernel emulates the read for user space under HWCAP_CPUID.
    return asm volatile ("mrs %[midr], midr_el1"
        : [midr] "=r" (-> u64),
    );
}

const central_processor = std.unicode.utf8ToUtf16LeStringLiteral("HARDWARE\\DESCRIPTION\\System\\CentralProcessor\\0");

/// MIDR_EL1 of processor 0 as Windows keeps it, the 64-bit value `CP 4000`.
pub fn registryMidr() ?u64 {
    var value: u64 = 0;
    var len: windows.DWORD = @sizeOf(u64);
    // RRF_RT_REG_QWORD (winreg.h): a value of another type is an error.
    const status = RegGetValueW(windows.HKEY_LOCAL_MACHINE, central_processor, std.unicode.utf8ToUtf16LeStringLiteral("CP 4000"), 0x40, null, &value, &len);
    return if (status == 0 and len == @sizeOf(u64)) value else null;
}

/// The processor's name as Windows keeps it, `ProcessorNameString`, read into `buffer` with the
/// zero that ends it left out; empty where there is none or it is longer.
pub fn registryName(buffer: []u16) []const u16 {
    var len: windows.DWORD = @intCast(@min(@sizeOf(u16) * buffer.len, std.math.maxInt(windows.DWORD))); // safe: at most the type's largest
    // RRF_RT_REG_SZ (winreg.h), which ends the text with a zero whatever is kept.
    const status = RegGetValueW(windows.HKEY_LOCAL_MACHINE, central_processor, std.unicode.utf8ToUtf16LeStringLiteral("ProcessorNameString"), 0x2, null, buffer.ptr, &len);
    if (status != 0) return &.{};
    return std.mem.sliceTo(buffer[0..@min(len / @sizeOf(u16), buffer.len)], 0);
}

extern "advapi32" fn RegGetValueW(key: windows.HKEY, subkey: windows.LPCWSTR, value: windows.LPCWSTR, flags: windows.DWORD, kind: ?*windows.DWORD, data: *anyopaque, len: *windows.DWORD) callconv(.winapi) windows.LSTATUS;

/// One of Windows' records of the processors of this thread's group,
/// SYSTEM_LOGICAL_PROCESSOR_INFORMATION (winnt.h). `cache` holds only where `relationship` is
/// `relation_cache`.
pub const LogicalRecord = extern struct {
    /// The group's processors it is about, one bit each.
    processors: usize,
    relationship: u32,
    cache: extern union {
        descriptor: extern struct { level: u8, ways: u8, line: u16, size: u32, kind: u32 },
        reserved: [2]u64,
    },

    /// LOGICAL_PROCESSOR_RELATIONSHIP's RelationCache.
    pub const relation_cache = 2;
};

/// Windows' records, read into `buffer`; empty where they are more than it holds.
pub fn logicalRecords(buffer: []LogicalRecord) []const LogicalRecord {
    var len: windows.DWORD = @intCast(@min(@sizeOf(LogicalRecord) * buffer.len, std.math.maxInt(windows.DWORD))); // safe: at most the type's largest
    if (!kernel32.GetLogicalProcessorInformation(buffer.ptr, &len).toBool()) return &.{};
    return buffer[0..@min(len / @sizeOf(LogicalRecord), buffer.len)];
}

/// The file `path` that Linux's sysfs keeps of a cache, read into `buffer`; null where it cannot
/// be read, as a virtual machine's often cannot.
pub fn cacheFile(io: std.Io, path: []const u8, buffer: []u8) std.Io.Cancelable!?[]const u8 {
    // glint-ignore: Z026 -- whatever keeps the file from being read, the answer is that it is not known
    return std.Io.Dir.cwd().readFile(io, path, buffer) catch |err| switch (err) {
        error.Canceled => return error.Canceled,
        else => return null,
    };
}

const kernel32 = struct {
    extern "kernel32" fn IsProcessorFeaturePresent(feature: windows.PF) callconv(.winapi) windows.BOOL;
    extern "kernel32" fn GetLogicalProcessorInformation(records: [*]LogicalRecord, len: *windows.DWORD) callconv(.winapi) windows.BOOL;
    extern "kernel32" fn GetModuleHandleW(name: windows.LPCWSTR) callconv(.winapi) ?windows.HMODULE;
    extern "kernel32" fn GetProcAddress(module: windows.HMODULE, name: windows.LPCSTR) callconv(.winapi) ?windows.FARPROC;

    /// kernel32's function `name`, for one a supported Windows may not have: importing it would
    /// keep the program from starting there.
    fn find(comptime F: type, name: [:0]const u8) ?F {
        const module = GetModuleHandleW(std.unicode.utf8ToUtf16LeStringLiteral("kernel32.dll")) orelse return null;
        const address = GetProcAddress(module, name) orelse return null;
        // safe: `F` is the function's type as winbase.h declares it
        return @ptrCast(@alignCast(address));
    }
};
