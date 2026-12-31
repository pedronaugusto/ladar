# ladar

ladar tells Zig code which instruction-set extensions the CPU it runs on has, for kernels that need more than the
target's baseline: a checksum on carryless multiply, a string search on byte shuffles, a cipher on AES instructions.
A feature the target guarantees is known at compile time and costs nothing; any other is detected once, on first use,
and kept in one atomic cell per process. It depends on aegis alone and holds no kernels: a user builds each of its
own as a module with the feature enabled (Zig sets CPU features per module) and enters it where `has` says so.

## Install

Requires Zig 0.17.1. Fetch with `zig fetch --save "git+https://github.com/pedronaugusto/ladar#v0.2.0"`, then
obtain the `ladar` module through `b.dependency` and add it to your module's imports. It depends on
[aegis](https://github.com/pedronaugusto/aegis) alone. See [the design](docs/design.md) for how each feature is
detected and the rules for adding one.

## Stability

ladar is 0.x and tracks Zig 0.17.x. A breaking change comes only in a minor release (0.2 to 0.3), with a CHANGELOG
entry saying what changed and what to write instead; a patch release never breaks.

A feature, once listed, keeps its name and meaning, and the answer for it only grows: a new operating system that can
detect it, or a target that guarantees it. It never becomes a yes the processor or the system did not give. Features are
added, never removed or renamed, within a major version; an addition is a minor version, so code should not switch over
`Feature` exhaustively. A feature a user needs that is not listed is added here, with its detection on each operating
system (or the line saying where only the baseline gives it), never detected by the user itself.

## Usage

Build each kernel as a module of its own with the feature enabled, and enter it where `has` says so:

<!-- BEGIN GENERATED zig build docs -- dispatch -->
```zig
const ladar = @import("ladar");

fn sum(bytes: []const u8) u32 {
    // The wide kernel is referenced only where the target can have AVX2 at all,
    // and entered only where this CPU has it; anywhere else, the portable one.
    if (ladar.has(.x86_avx2)) return sumWide(bytes);
    return sumPortable(bytes);
}
```
<!-- END GENERATED -->

The whole set, for logging or a choice made once:

<!-- BEGIN GENERATED zig build docs -- features -->
```zig
const ladar = @import("ladar");

// Every feature this CPU has: at least what the target guarantees.
const have = ladar.features();
std.debug.assert(have.supersetOf(ladar.guaranteed));
// A set to keep or log; `has` is the one to branch on, comptime where it can be.
std.debug.assert(have.contains(.x86_avx2) == ladar.has(.x86_avx2));
```
<!-- END GENERATED -->

A feature turned off, to test what stands in for a kernel, or to run a program without one on a machine where it
misbehaves:

<!-- BEGIN GENERATED zig build docs -- turn-off -->
```zig
const ladar = @import("ladar");

// Off for the whole process, with all that needs it: AVX2, FMA, AVX-512.
const off = ladar.turnOff(.initOne(.x86_avx));
// The portable sum is taken here, unless the target itself guarantees AVX2.
std.debug.assert(sum(bytes) == sumPortable(bytes));
off.restore();
```
<!-- END GENERATED -->

Which processor it is, and what caches it has:

<!-- BEGIN GENERATED zig build docs -- processor -->
```zig
const ladar = @import("ladar");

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
```
<!-- END GENERATED -->

## API

- `has(feature)`: whether this CPU has it. Comptime-true where the target guarantees it (no check runs),
  comptime-false where it can be neither guaranteed nor detected (the kernel is never referenced), else the detected
  answer.
- `available(feature)`: comptime; whether a kernel for it is worth building on this target at all.
- `features()`: every feature this CPU has, as a `Set`. `guaranteed`: the target's, at compile time.
- `turnOff(set)`: from here on, for the whole process, `has` answers as on a CPU without these features and without all
  that need one of them. It says what it took and what it could not, since the target guarantees it (`kept`: build for
  an older target to test without that), and `restore` undoes it. A program calls it at its start, before a kernel is
  chosen; it reads no environment variable and no file, so which features to leave out is the program's to say. Nothing
  turns a feature on.
- `processor()`: the maker's numbers for this processor and the name it is sold under. `caches(io)`: its caches, with
  size, line and ways. Both ask each time they are called.
- `allowTiles()`: asks the system for AMX's tiles, for the whole process.

## Features

A closed list per architecture. NEON (AArch64) and SSE2 (x86-64) are their architectures' baselines and are not
listed. A feature is had when its bit is set, the operating system keeps the registers it uses, and everything under
"Needs" is had too: a module built with the feature is compiled with those as well. The x86-64 levels are features
like any other, for a kernel built with `-mcpu=x86_64_v3`.

### x86-64

| Feature | What | CPUID | Needs |
|---|---|---|---|
| `x86_sse3` | SSE3 | 1, ECX 0 |  |
| `x86_ssse3` | PSHUFB and the other SSSE3 instructions | 1, ECX 9 | `x86_sse3` |
| `x86_sse41` | SSE4.1 | 1, ECX 19 | `x86_ssse3` |
| `x86_sse42` | CRC32 (SSE4.2) | 1, ECX 20 | `x86_sse41` |
| `x86_popcnt` | POPCNT | 1, ECX 23 |  |
| `x86_movbe` | MOVBE | 1, ECX 22 |  |
| `x86_cx16` | CMPXCHG16B | 1, ECX 13 |  |
| `x86_sahf` | LAHF and SAHF in 64-bit mode | 8000_0001H, ECX 0 |  |
| `x86_rdrand` | RDRAND | 1, ECX 30 |  |
| `x86_rdseed` | RDSEED | 7, EBX 18 |  |
| `x86_pclmul` | PCLMULQDQ with SSE4.1 | 1, ECX 1 | `x86_sse41` |
| `x86_aes` | AES-NI | 1, ECX 25 |  |
| `x86_sha` | SHA extensions | 7, EBX 29 |  |
| `x86_gfni` | Galois field instructions on SSE registers; on wider ones with AVX or AVX-512 | 7, ECX 8 |  |
| `x86_lzcnt` | LZCNT, which a processor without it runs as BSR: another result, and no fault | 8000_0001H, ECX 5 |  |
| `x86_bmi1` | ANDN, BEXTR, BLSI, BLSMSK, BLSR and TZCNT (BMI1) | 7, EBX 3 |  |
| `x86_bmi2` | BZHI, MULX, PDEP, PEXT and the flagless shifts (BMI2) | 7, EBX 8 |  |
| `x86_adx` | ADCX and ADOX (ADX) | 7, EBX 19 |  |
| `x86_bmi2_adx` | MULX, ADCX and ADOX (BMI2 and ADX together) |  | `x86_bmi2`, `x86_adx` |
| `x86_avx` | AVX, with the operating system saving YMM state | 1, ECX 28; XCR0 1, 2 | `x86_sse42` |
| `x86_fma` | Three-operand fused multiply-add (FMA3) | 1, ECX 12 | `x86_avx` |
| `x86_f16c` | Half-precision conversion, VCVTPH2PS (F16C) | 1, ECX 29 | `x86_avx` |
| `x86_avx2` | AVX2 with the operating system saving YMM state | 7, EBX 5 | `x86_avx` |
| `x86_vaes` | AES instructions on 256-bit registers (with AVX2) | 7, ECX 9 | `x86_avx2`, `x86_aes` |
| `x86_vpclmul` | VPCLMULQDQ on 256-bit registers (with AVX2) | 7, ECX 10 | `x86_avx2`, `x86_pclmul` |
| `x86_avxvnni` | VPDPBUSD in its VEX form (AVX-VNNI) | 7.1, EAX 4 | `x86_avx2` |
| `x86_avxifma` | 52-bit integer multiply-add in its VEX form (AVX-IFMA) | 7.1, EAX 23 | `x86_avx2` |
| `x86_avxvnniint8` | VPDPBSSD and its kin (AVX-VNNI-INT8) | 7.1, EDX 4 | `x86_avx2` |
| `x86_avxvnniint16` | VPDPWSUD and its kin (AVX-VNNI-INT16) | 7.1, EDX 10 | `x86_avx2` |
| `x86_avxneconvert` | BFloat16 and half-precision conversions in their VEX form (AVX-NE-CONVERT) | 7.1, EDX 5 | `x86_avx2` |
| `x86_sha512` | SHA-512 instructions | 7.1, EAX 0 | `x86_avx2` |
| `x86_sm3` | SM3 instructions | 7.1, EAX 1 | `x86_avx` |
| `x86_sm4` | SM4 instructions | 7.1, EAX 2 | `x86_avx2` |
| `x86_avx512f` | AVX-512 Foundation, with the operating system saving opmask and ZMM state | 7, EBX 16; XCR0 5 to 7 | `x86_avx2`, `x86_fma`, `x86_f16c` |
| `x86_avx512cd` | AVX-512 conflict detection | 7, EBX 28 | `x86_avx512f` |
| `x86_avx512bw` | AVX-512 on bytes and words | 7, EBX 30 | `x86_avx512f` |
| `x86_avx512dq` | AVX-512 on doublewords and quadwords | 7, EBX 17 | `x86_avx512f` |
| `x86_avx512vl` | AVX-512 on 128- and 256-bit registers | 7, EBX 31 | `x86_avx512f` |
| `x86_avx512ifma` | AVX-512 52-bit integer multiply-add | 7, EBX 21 | `x86_avx512f` |
| `x86_avx512vbmi` | AVX-512 byte permutes, VPERMB | 7, ECX 1 | `x86_avx512bw` |
| `x86_avx512vbmi2` | AVX-512 byte and word compress, expand and funnel shifts | 7, ECX 6 | `x86_avx512bw` |
| `x86_avx512vnni` | AVX-512 VPDPBUSD | 7, ECX 11 | `x86_avx512f` |
| `x86_avx512bitalg` | AVX-512 VPOPCNTB and VPSHUFBITQMB | 7, ECX 12 | `x86_avx512bw` |
| `x86_avx512vpopcntdq` | AVX-512 VPOPCNTD and VPOPCNTQ | 7, ECX 14 | `x86_avx512f` |
| `x86_avx512bf16` | AVX-512 BFloat16, VDPBF16PS | 7.1, EAX 5 | `x86_avx512bw` |
| `x86_avx512fp16` | AVX-512 half-precision arithmetic | 7, EDX 23 | `x86_avx512bw` |
| `x86_avx512vp2intersect` | AVX-512 VP2INTERSECTD | 7, EDX 8 | `x86_avx512f` |
| `x86_amx_tile` | AMX tiles, for a process the operating system lets use them (`allowTiles`) | 7, EDX 24; XCR0 17, 18; the process's leave |  |
| `x86_amx_int8` | AMX 8-bit integer products | 7, EDX 25 | `x86_amx_tile` |
| `x86_amx_bf16` | AMX BFloat16 products | 7, EDX 22 | `x86_amx_tile` |
| `x86_amx_fp16` | AMX half-precision products | 7.1, EAX 21 | `x86_amx_tile` |
| `x86_amx_complex` | AMX complex half-precision products | 7.1, EDX 8 | `x86_amx_tile` |
| `x86_v2` | The x86-64-v2 level of the System V psABI: SSE4.2, POPCNT, CMPXCHG16B and SAHF |  | `x86_sse42`, `x86_popcnt`, `x86_cx16`, `x86_sahf` |
| `x86_v3` | The x86-64-v3 level: v2 with AVX2, FMA, F16C, BMI1, BMI2, LZCNT and MOVBE |  | `x86_v2`, `x86_avx2`, `x86_fma`, `x86_f16c`, `x86_bmi1`, `x86_bmi2`, `x86_lzcnt`, `x86_movbe` |
| `x86_v4` | The x86-64-v4 level: v3 with AVX-512 F, BW, CD, DQ and VL |  | `x86_v3`, `x86_avx512f`, `x86_avx512bw`, `x86_avx512cd`, `x86_avx512dq`, `x86_avx512vl` |

### AArch64

Darwin's names stand behind `hw.optional.arm.`, `armv8_crc32` behind `hw.optional.`; Windows' behind `PF_ARM_` and
before `_AVAILABLE`, `_INSTRUCTIONS` left out.

| Feature | What | Darwin | Linux, FreeBSD, OpenBSD | Windows | Needs |
|---|---|---|---|---|---|
| `arm_crc` | CRC32 instructions (FEAT_CRC32) | `armv8_crc32` | `AT_HWCAP` 7 | `V8_CRC32` |  |
| `arm_aes` | AES instructions (FEAT_AES) | `FEAT_AES` | `AT_HWCAP` 3 | `V8_CRYPTO` |  |
| `arm_pmull` | Polynomial multiply, PMULL and PMULL2 (FEAT_PMULL) | `FEAT_PMULL` | `AT_HWCAP` 4 | `V8_CRYPTO` | `arm_aes` |
| `arm_sha1` | SHA-1 instructions (FEAT_SHA1) | `FEAT_SHA1` | `AT_HWCAP` 5 | `V8_CRYPTO` |  |
| `arm_sha2` | SHA-256 instructions (FEAT_SHA256) | `FEAT_SHA256` | `AT_HWCAP` 6 | `V8_CRYPTO` |  |
| `arm_sha3` | Three-way exclusive or, EOR3 (FEAT_SHA3) | `FEAT_SHA3` | `AT_HWCAP` 17 | `SHA3` | `arm_sha2` |
| `arm_sha512` | SHA-512 instructions (FEAT_SHA512) | `FEAT_SHA512` | `AT_HWCAP` 21 | `SHA512` | `arm_sha2` |
| `arm_sm3` | SM3 instructions (FEAT_SM3) | — | `AT_HWCAP` 18 | — |  |
| `arm_sm4` | SM4 instructions (FEAT_SM4) | — | `AT_HWCAP` 19 | — |  |
| `arm_dotprod` | UDOT (FEAT_DotProd) | `FEAT_DotProd` | `AT_HWCAP` 20 | `V82_DP` |  |
| `arm_lse` | Atomic instructions, CAS and LDADD (FEAT_LSE) | `FEAT_LSE` | `AT_HWCAP` 8 | `V81_ATOMIC` |  |
| `arm_lse2` | Single-copy atomic 16-byte loads and stores (FEAT_LSE2) | `FEAT_LSE2` | `AT_HWCAP` 25 | `LSE2` |  |
| `arm_lse128` | 128-bit atomic instructions, LDCLRP and SWPP (FEAT_LSE128) | — | `AT_HWCAP2` 47 | — | `arm_lse` |
| `arm_rcpc` | Load-acquire RCpc, LDAPR (FEAT_LRCPC) | `FEAT_LRCPC` | `AT_HWCAP` 15 | `V83_LRCPC` |  |
| `arm_rcpc2` | LDAPUR and STLUR (FEAT_LRCPC2) | `FEAT_LRCPC2` | `AT_HWCAP` 26 | — | `arm_rcpc` |
| `arm_rcpc3` | LDIAPP and STILP (FEAT_LRCPC3) | — | `AT_HWCAP2` 46 | — | `arm_rcpc2` |
| `arm_rdm` | Rounding doubling multiply accumulate, SQRDMLAH (FEAT_RDM) | `FEAT_RDM` | `AT_HWCAP` 12 | — |  |
| `arm_fp16` | Half-precision arithmetic, scalar and vector (FEAT_FP16) | `FEAT_FP16` | `AT_HWCAP` 9 and 10 | `V82_FP16` or `SVE` |  |
| `arm_fhm` | Half-precision widening multiply, FMLAL (FEAT_FHM) | `FEAT_FHM` | `AT_HWCAP` 23 | — | `arm_fp16` |
| `arm_bf16` | BFloat16, BFDOT and BFMMLA (FEAT_BF16) | `FEAT_BF16` | `AT_HWCAP2` 14 | `V86_BF16` |  |
| `arm_i8mm` | 8-bit integer matrix multiply, SMMLA (FEAT_I8MM) | `FEAT_I8MM` | `AT_HWCAP2` 13 | `V82_I8MM` |  |
| `arm_fcma` | Complex arithmetic, FCMLA (FEAT_FCMA) | `FEAT_FCMA` | `AT_HWCAP` 14 | — |  |
| `arm_jscvt` | FJCVTZS (FEAT_JSCVT) | `FEAT_JSCVT` | `AT_HWCAP` 13 | `V83_JSCVT` |  |
| `arm_frintts` | Rounding to a 32- or 64-bit integral value, FRINT32Z (FEAT_FRINTTS) | `FEAT_FRINTTS` | `AT_HWCAP2` 8 | — |  |
| `arm_flagm` | Flag manipulation, CFINV and RMIF (FEAT_FlagM) | `FEAT_FlagM` | `AT_HWCAP` 27 | — |  |
| `arm_flagm2` | AXFLAG and XAFLAG (FEAT_FlagM2) | `FEAT_FlagM2` | `AT_HWCAP2` 7 | — | `arm_flagm` |
| `arm_dit` | Data-independent timing, PSTATE.DIT (FEAT_DIT) | `FEAT_DIT` | `AT_HWCAP` 24 | — |  |
| `arm_rng` | Random numbers, RNDR (FEAT_RNG) | — | `AT_HWCAP2` 16 | — |  |
| `arm_cssc` | Scalar ABS, CNT, CTZ, SMAX (FEAT_CSSC) | `FEAT_CSSC` | `AT_HWCAP2` 34 | — |  |
| `arm_mops` | Memory copy and set, CPYP and SETP (FEAT_MOPS) | — | `AT_HWCAP2` 43 | — |  |
| `arm_sve` | Scalable vectors (FEAT_SVE) | — | `AT_HWCAP` 22 | `SVE` | `arm_fp16` |
| `arm_sve2` | SVE2 (FEAT_SVE2) | — | `AT_HWCAP2` 1 | `SVE2` | `arm_sve` |
| `arm_sve2p1` | SVE2.1 (FEAT_SVE2p1) | — | `AT_HWCAP2` 36 | `SVE2_1` | `arm_sve2` |
| `arm_sve_aes` | SVE2 AES instructions (FEAT_SVE_AES) | — | `AT_HWCAP2` 2 | `SVE_AES` | `arm_sve2`, `arm_aes` |
| `arm_sve_pmull128` | SVE2 128-bit PMULLB and PMULLT (FEAT_SVE_PMULL128) | — | `AT_HWCAP2` 3 | `SVE_PMULL128` | `arm_sve_aes` |
| `arm_sve_bitperm` | SVE2 bit permutes, BDEP and BEXT (FEAT_SVE_BitPerm) | — | `AT_HWCAP2` 4 | `SVE_BITPERM` | `arm_sve2` |
| `arm_sve_sha3` | SVE2 RAX1 (FEAT_SVE_SHA3) | — | `AT_HWCAP2` 5 | `SVE_SHA3` | `arm_sve2`, `arm_sha3` |
| `arm_sve_sm4` | SVE2 SM4 instructions (FEAT_SVE_SM4) | — | `AT_HWCAP2` 6 | `SVE_SM4` | `arm_sve2`, `arm_sm4` |
| `arm_sve_f32mm` | SVE single-precision matrix multiply (FEAT_F32MM) | — | `AT_HWCAP2` 10 | `SVE_F32MM` | `arm_sve` |
| `arm_sve_f64mm` | SVE double-precision matrix multiply (FEAT_F64MM) | — | `AT_HWCAP2` 11 | `SVE_F64MM` | `arm_sve` |
| `arm_sme` | Scalable matrices and streaming mode (FEAT_SME) | `FEAT_SME` | `AT_HWCAP2` 23 | `SME` | `arm_fp16`, `arm_bf16` |
| `arm_sme2` | SME2 (FEAT_SME2) | `FEAT_SME2` | `AT_HWCAP2` 37 | `SME2` | `arm_sme` |
| `arm_sme2p1` | SME2.1 (FEAT_SME2p1) | `FEAT_SME2p1` | `AT_HWCAP2` 38 | `SME2_1` | `arm_sme2` |
| `arm_sme_f64f64` | SME double-precision outer products (FEAT_SME_F64F64) | `FEAT_SME_F64F64` | `AT_HWCAP2` 25 | `SME_F64F64` | `arm_sme` |
| `arm_sme_i16i64` | SME 16-bit to 64-bit outer products (FEAT_SME_I16I64) | `FEAT_SME_I16I64` | `AT_HWCAP2` 24 | `SME_I16I64` | `arm_sme` |
| `arm_sme_fa64` | Every instruction in streaming mode (FEAT_SME_FA64) | — | `AT_HWCAP2` 30 | `SME_FA64` | `arm_sme`, `arm_sve2` |

### RISC-V

| Feature | What | `RISCV_HWPROBE_KEY_IMA_EXT_0` | Needs |
|---|---|---|---|
| `riscv_v` | Vectors, version 1.0, which the kernel lets this process use (V) | bit 2; `AT_HWCAP` 21 |  |
| `riscv_zba` | Address generation, sh1add (Zba) | bit 3 |  |
| `riscv_zbb` | Basic bit manipulation (Zbb) | bit 4 |  |
| `riscv_zbs` | Single-bit instructions (Zbs) | bit 5 |  |
| `riscv_zbc` | Carryless multiply, clmul, clmulh and clmulr (Zbc) | bit 7 |  |
| `riscv_zbkb` | Bit manipulation for cryptography (Zbkb) | bit 8 |  |
| `riscv_zbkc` | Carryless multiply for cryptography, clmul and clmulh (Zbkc) | bit 9 |  |
| `riscv_zbkx` | Crossbar permutes, xperm4 and xperm8 (Zbkx) | bit 10 |  |
| `riscv_zknd` | AES decryption (Zknd) | bit 11 |  |
| `riscv_zkne` | AES encryption (Zkne) | bit 12 |  |
| `riscv_zknh` | SHA-2 (Zknh) | bit 13 |  |
| `riscv_zksed` | SM4 (Zksed) | bit 14 |  |
| `riscv_zksh` | SM3 (Zksh) | bit 15 |  |
| `riscv_zfhmin` | Half-precision loads, stores and conversions (Zfhmin) | bit 28 |  |
| `riscv_zfh` | Half-precision arithmetic (Zfh) | bit 27 | `riscv_zfhmin` |
| `riscv_zfa` | Additional floating-point instructions, fli and fminm (Zfa) | bit 32 |  |
| `riscv_zicond` | Conditional zeroing, czero.eqz (Zicond) | bit 35 |  |
| `riscv_zacas` | Compare-and-swap, amocas (Zacas) | bit 34 |  |
| `riscv_zvfh` | Vector half-precision arithmetic (Zvfh) | bit 30 | `riscv_v`, `riscv_zfhmin` |
| `riscv_zvkb` | Vector bit manipulation for cryptography (Zvkb) | bit 19 | `riscv_v` |
| `riscv_zvbb` | Vector basic bit manipulation (Zvbb) | bit 17 | `riscv_zvkb` |
| `riscv_zvbc` | Vector carryless multiply (Zvbc) | bit 18 | `riscv_v` |
| `riscv_zvkg` | Vector GHASH (Zvkg) | bit 20 | `riscv_v` |
| `riscv_zvkned` | Vector AES (Zvkned) | bit 21 | `riscv_v` |
| `riscv_zvknha` | Vector SHA-256 (Zvknha) | bit 22 | `riscv_v` |
| `riscv_zvknhb` | Vector SHA-256 and SHA-512 (Zvknhb) | bit 23 | `riscv_v` |
| `riscv_zvksed` | Vector SM4 (Zvksed) | bit 24 | `riscv_v` |
| `riscv_zvksh` | Vector SM3 (Zvksh) | bit 25 | `riscv_v` |

A dash is a system that cannot be asked: there the answer is no, unless the target guarantees the feature. The same
holds for AArch64 on any system not named, for FreeBSD and OpenBSD in a program that does not link libc (the words come
from its `elf_aux_info`), for RISC-V anywhere but Linux, and for 32-bit processors, which have no feature listed.

Features on 256-bit registers and wider, and all that need them, count as detectable only under LLVM: Zig's own x86-64
backend does not realign a frame that keeps 32-byte vectors, so under it they are had only where the target guarantees
AVX and every caller is built with it.

**AMX.** Linux and Windows give a process the tiles only when it asks, since each thread's saved state and each
signal's frame grow by 8 KiB. `has(.x86_amx_tile)` says no until then: a program that wants them calls
`ladar.allowTiles()` once at its start, before its threads, and branches on what it returns.

## Processor and caches

| | x86-64 | Darwin on AArch64 | Linux on AArch64 | FreeBSD, OpenBSD on AArch64 | Windows on AArch64 | Linux on RISC-V |
|---|---|---|---|---|---|---|
| Numbers | CPUID: maker, family, model, stepping | `hw.cpufamily`, `hw.cpusubfamily` | MIDR_EL1 | MIDR_EL1, with libc | the registry's `CP 4000` | mvendorid, marchid, mimpid |
| Name | CPUID 8000_0002H to 4H | `machdep.cpu.brand_string` | — | — | `ProcessorNameString` | — |
| Caches | CPUID 4, or 8000_001DH on AMD | `hw.perflevel0` | sysfs | — | processor records | sysfs |

A dash, or a system not named, is `unknown`, an empty name or no caches. The numbers choose between two kernels that
both run here; whether one runs is `has`'s to say, never a model's. ladar has no list of processors' names: it would be
out of date with every new one, and the numbers are what a list would be looked up by. On a processor with several
kinds of core, the answer is of the core that runs the call (x86-64, and MIDR_EL1), of processor 0 (sysfs, Windows) or
of the fastest kind (Darwin).

## Scope

- It holds no kernels, and does not choose between two that both run here: it gives the numbers to choose by.
- It has no list of processors' names, and derives no feature from a model: a feature is had when the processor and
  the operating system say so.
- It turns no feature on, but for AMX's tiles on request; nothing outside the program turns one off.
- It measures nothing: no clock rate, no count of cores, no cost of an instruction.
- 32-bit processors have no feature listed.

## Testing

`bay test` runs the units: the detected set against the target's guarantees and the operating system's report on the
machine that runs them, and the decoding of every system's words against the tables above, written out a second time:
each bit alone, all but each, and any words (a seeded property), on every machine, so x86-64 decoding is tested on
AArch64 too. What each feature needs is checked against the compiler's own table of what implies what. On Linux they run
twice, with libc linked and without it. `bay test --fuzz` searches the decoding further under Zig's fuzzer; CI does so
every night, and runs the tests under ThreadSanitizer for the detection cell.
[shakedown](https://github.com/pedronaugusto/shakedown) is a dev dependency only, for the property.

## Licence

MIT.
