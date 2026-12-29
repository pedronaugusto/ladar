//! Every feature ladar answers for, once: what a kernel's module is built with to use it, where
//! the processor or the operating system says it is there, and what else it needs. Detection,
//! turning a feature off and the target's guarantees all read this table; nothing is asked here.
//!
//! The columns are the sources' own: CPUID's bits as the Intel SDM lists them (volume 2A, CPUID,
//! "Information Returned by CPUID Instruction") and, for leaf 8000_0001H, the AMD APM (volume 3,
//! appendix E.4.2); Linux's `AT_HWCAP` and `AT_HWCAP2` (asm/hwcap.h for arm64), which FreeBSD and
//! OpenBSD give with the same bits (machine/elf.h); Darwin's `hw.optional.arm` names (arm/
//! cpu_capabilities_public.h); Windows' processor features (winnt.h); and Linux's riscv_hwprobe
//! (asm/hwprobe.h).
const std = @import("std");
const X86 = std.Target.x86.Feature;
const Aarch64 = std.Target.aarch64.Feature;
const Riscv = std.Target.riscv.Feature;
const WindowsFeature = std.os.windows.PF;

/// One extension, or a group the kernels need together. NEON (AArch64) and SSE2 (x86-64) are
/// their architectures' baselines and are not listed.
pub const Feature = enum(u8) {
    /// AArch64 CRC32 instructions (FEAT_CRC32).
    arm_crc,
    /// AArch64 polynomial multiply, PMULL and PMULL2 (FEAT_PMULL).
    arm_pmull,
    /// AArch64 AES instructions (FEAT_AES).
    arm_aes,
    /// AArch64 SHA-1 instructions (FEAT_SHA1).
    arm_sha1,
    /// AArch64 SHA-256 instructions (FEAT_SHA256).
    arm_sha2,
    /// AArch64 three-way exclusive or, EOR3 (FEAT_SHA3).
    arm_sha3,
    /// AArch64 UDOT (FEAT_DotProd).
    arm_dotprod,
    /// x86 PSHUFB and the other SSSE3 instructions.
    x86_ssse3,
    /// x86 CRC32 (SSE4.2).
    x86_sse42,
    /// x86 PCLMULQDQ with SSE4.1.
    x86_pclmul,
    /// x86 AES-NI.
    x86_aes,
    /// x86 AVX2 with the operating system saving YMM state.
    x86_avx2,
    /// x86 VPCLMULQDQ on 256-bit registers (with AVX2).
    x86_vpclmul,
    /// x86 MULX, ADCX and ADOX (BMI2 and ADX together).
    x86_bmi2_adx,
    /// x86 SHA extensions.
    x86_sha,

    /// AArch64 SHA-512 instructions (FEAT_SHA512).
    arm_sha512,
    /// AArch64 SM3 instructions (FEAT_SM3).
    arm_sm3,
    /// AArch64 SM4 instructions (FEAT_SM4).
    arm_sm4,
    /// AArch64 atomic instructions, CAS and LDADD (FEAT_LSE).
    arm_lse,
    /// AArch64 single-copy atomic 16-byte loads and stores (FEAT_LSE2).
    arm_lse2,
    /// AArch64 128-bit atomic instructions, LDCLRP and SWPP (FEAT_LSE128).
    arm_lse128,
    /// AArch64 load-acquire RCpc, LDAPR (FEAT_LRCPC).
    arm_rcpc,
    /// AArch64 LDAPUR and STLUR (FEAT_LRCPC2).
    arm_rcpc2,
    /// AArch64 LDIAPP and STILP (FEAT_LRCPC3).
    arm_rcpc3,
    /// AArch64 rounding doubling multiply accumulate, SQRDMLAH (FEAT_RDM).
    arm_rdm,
    /// AArch64 half-precision arithmetic, scalar and vector (FEAT_FP16).
    arm_fp16,
    /// AArch64 half-precision widening multiply, FMLAL (FEAT_FHM).
    arm_fhm,
    /// AArch64 BFloat16, BFDOT and BFMMLA (FEAT_BF16).
    arm_bf16,
    /// AArch64 8-bit integer matrix multiply, SMMLA (FEAT_I8MM).
    arm_i8mm,
    /// AArch64 complex arithmetic, FCMLA (FEAT_FCMA).
    arm_fcma,
    /// AArch64 FJCVTZS (FEAT_JSCVT).
    arm_jscvt,
    /// AArch64 rounding to a 32- or 64-bit integral value, FRINT32Z (FEAT_FRINTTS).
    arm_frintts,
    /// AArch64 flag manipulation, CFINV and RMIF (FEAT_FlagM).
    arm_flagm,
    /// AArch64 AXFLAG and XAFLAG (FEAT_FlagM2).
    arm_flagm2,
    /// AArch64 data-independent timing, PSTATE.DIT (FEAT_DIT).
    arm_dit,
    /// AArch64 random numbers, RNDR (FEAT_RNG).
    arm_rng,
    /// AArch64 scalar ABS, CNT, CTZ, SMAX (FEAT_CSSC).
    arm_cssc,
    /// AArch64 memory copy and set, CPYP and SETP (FEAT_MOPS).
    arm_mops,
    /// AArch64 scalable vectors (FEAT_SVE).
    arm_sve,
    /// AArch64 SVE2 (FEAT_SVE2).
    arm_sve2,
    /// AArch64 SVE2.1 (FEAT_SVE2p1).
    arm_sve2p1,
    /// AArch64 SVE2 AES instructions (FEAT_SVE_AES).
    arm_sve_aes,
    /// AArch64 SVE2 128-bit PMULLB and PMULLT (FEAT_SVE_PMULL128).
    arm_sve_pmull128,
    /// AArch64 SVE2 bit permutes, BDEP and BEXT (FEAT_SVE_BitPerm).
    arm_sve_bitperm,
    /// AArch64 SVE2 RAX1 (FEAT_SVE_SHA3).
    arm_sve_sha3,
    /// AArch64 SVE2 SM4 instructions (FEAT_SVE_SM4).
    arm_sve_sm4,
    /// AArch64 SVE single-precision matrix multiply (FEAT_F32MM).
    arm_sve_f32mm,
    /// AArch64 SVE double-precision matrix multiply (FEAT_F64MM).
    arm_sve_f64mm,
    /// AArch64 scalable matrices and streaming mode (FEAT_SME).
    arm_sme,
    /// AArch64 SME2 (FEAT_SME2).
    arm_sme2,
    /// AArch64 SME2.1 (FEAT_SME2p1).
    arm_sme2p1,
    /// AArch64 SME double-precision outer products (FEAT_SME_F64F64).
    arm_sme_f64f64,
    /// AArch64 SME 16-bit to 64-bit outer products (FEAT_SME_I16I64).
    arm_sme_i16i64,
    /// AArch64 every instruction in streaming mode (FEAT_SME_FA64).
    arm_sme_fa64,

    /// x86 SSE3.
    x86_sse3,
    /// x86 SSE4.1.
    x86_sse41,
    /// x86 POPCNT.
    x86_popcnt,
    /// x86 MOVBE.
    x86_movbe,
    /// x86 CMPXCHG16B.
    x86_cx16,
    /// x86 LAHF and SAHF in 64-bit mode.
    x86_sahf,
    /// x86 RDRAND.
    x86_rdrand,
    /// x86 RDSEED.
    x86_rdseed,
    /// x86 LZCNT, which a processor without it runs as BSR: another result, and no fault.
    x86_lzcnt,
    /// x86 ANDN, BEXTR, BLSI, BLSMSK, BLSR and TZCNT (BMI1).
    x86_bmi1,
    /// x86 BZHI, MULX, PDEP, PEXT and the flagless shifts (BMI2).
    x86_bmi2,
    /// x86 ADCX and ADOX (ADX).
    x86_adx,
    /// x86 Galois field instructions on SSE registers; on wider ones with AVX or AVX-512.
    x86_gfni,
    /// x86 AVX, with the operating system saving YMM state.
    x86_avx,
    /// x86 three-operand fused multiply-add (FMA3).
    x86_fma,
    /// x86 half-precision conversion, VCVTPH2PS (F16C).
    x86_f16c,
    /// x86 AES instructions on 256-bit registers (with AVX2).
    x86_vaes,
    /// x86 VPDPBUSD in its VEX form (AVX-VNNI).
    x86_avxvnni,
    /// x86 52-bit integer multiply-add in its VEX form (AVX-IFMA).
    x86_avxifma,
    /// x86 VPDPBSSD and its kin (AVX-VNNI-INT8).
    x86_avxvnniint8,
    /// x86 VPDPWSUD and its kin (AVX-VNNI-INT16).
    x86_avxvnniint16,
    /// x86 BFloat16 and half-precision conversions in their VEX form (AVX-NE-CONVERT).
    x86_avxneconvert,
    /// x86 SHA-512 instructions.
    x86_sha512,
    /// x86 SM3 instructions.
    x86_sm3,
    /// x86 SM4 instructions.
    x86_sm4,
    /// x86 AVX-512 Foundation, with the operating system saving opmask and ZMM state.
    x86_avx512f,
    /// x86 AVX-512 conflict detection.
    x86_avx512cd,
    /// x86 AVX-512 on bytes and words.
    x86_avx512bw,
    /// x86 AVX-512 on doublewords and quadwords.
    x86_avx512dq,
    /// x86 AVX-512 on 128- and 256-bit registers.
    x86_avx512vl,
    /// x86 AVX-512 52-bit integer multiply-add.
    x86_avx512ifma,
    /// x86 AVX-512 byte permutes, VPERMB.
    x86_avx512vbmi,
    /// x86 AVX-512 byte and word compress, expand and funnel shifts.
    x86_avx512vbmi2,
    /// x86 AVX-512 VPDPBUSD.
    x86_avx512vnni,
    /// x86 AVX-512 VPOPCNTB and VPSHUFBITQMB.
    x86_avx512bitalg,
    /// x86 AVX-512 VPOPCNTD and VPOPCNTQ.
    x86_avx512vpopcntdq,
    /// x86 AVX-512 BFloat16, VDPBF16PS.
    x86_avx512bf16,
    /// x86 AVX-512 half-precision arithmetic.
    x86_avx512fp16,
    /// x86 AVX-512 VP2INTERSECTD.
    x86_avx512vp2intersect,
    /// x86 AMX tiles, for a process the operating system lets use them (`allowTiles`).
    x86_amx_tile,
    /// x86 AMX 8-bit integer products.
    x86_amx_int8,
    /// x86 AMX BFloat16 products.
    x86_amx_bf16,
    /// x86 AMX half-precision products.
    x86_amx_fp16,
    /// x86 AMX complex half-precision products.
    x86_amx_complex,
    /// The x86-64-v2 level of the System V psABI: SSE4.2, POPCNT, CMPXCHG16B and SAHF.
    x86_v2,
    /// The x86-64-v3 level: v2 with AVX2, FMA, F16C, BMI1, BMI2, LZCNT and MOVBE.
    x86_v3,
    /// The x86-64-v4 level: v3 with AVX-512 F, BW, CD, DQ and VL.
    x86_v4,

    /// RISC-V vectors, version 1.0, which the kernel lets this process use (V).
    riscv_v,
    /// RISC-V address generation, sh1add (Zba).
    riscv_zba,
    /// RISC-V basic bit manipulation (Zbb).
    riscv_zbb,
    /// RISC-V carryless multiply, clmul, clmulh and clmulr (Zbc).
    riscv_zbc,
    /// RISC-V single-bit instructions (Zbs).
    riscv_zbs,
    /// RISC-V bit manipulation for cryptography (Zbkb).
    riscv_zbkb,
    /// RISC-V carryless multiply for cryptography, clmul and clmulh (Zbkc).
    riscv_zbkc,
    /// RISC-V crossbar permutes, xperm4 and xperm8 (Zbkx).
    riscv_zbkx,
    /// RISC-V AES decryption (Zknd).
    riscv_zknd,
    /// RISC-V AES encryption (Zkne).
    riscv_zkne,
    /// RISC-V SHA-2 (Zknh).
    riscv_zknh,
    /// RISC-V SM4 (Zksed).
    riscv_zksed,
    /// RISC-V SM3 (Zksh).
    riscv_zksh,
    /// RISC-V half-precision loads, stores and conversions (Zfhmin).
    riscv_zfhmin,
    /// RISC-V half-precision arithmetic (Zfh).
    riscv_zfh,
    /// RISC-V additional floating-point instructions, fli and fminm (Zfa).
    riscv_zfa,
    /// RISC-V conditional zeroing, czero.eqz (Zicond).
    riscv_zicond,
    /// RISC-V compare-and-swap, amocas (Zacas).
    riscv_zacas,
    /// RISC-V vector half-precision arithmetic (Zvfh).
    riscv_zvfh,
    /// RISC-V vector basic bit manipulation (Zvbb).
    riscv_zvbb,
    /// RISC-V vector carryless multiply (Zvbc).
    riscv_zvbc,
    /// RISC-V vector bit manipulation for cryptography (Zvkb).
    riscv_zvkb,
    /// RISC-V vector GHASH (Zvkg).
    riscv_zvkg,
    /// RISC-V vector AES (Zvkned).
    riscv_zvkned,
    /// RISC-V vector SHA-256 (Zvknha).
    riscv_zvknha,
    /// RISC-V vector SHA-256 and SHA-512 (Zvknhb).
    riscv_zvknhb,
    /// RISC-V vector SM4 (Zvksed).
    riscv_zvksed,
    /// RISC-V vector SM3 (Zvksh).
    riscv_zvksh,
};

/// Several features at once: those `features` finds this CPU to have, or those the
/// target guarantees.
pub const Set = std.EnumSet(Feature);

/// How many features there are.
pub const count = std.enums.values(Feature).len;

/// The register state beyond SSE's that the operating system must save for a feature. Only the
/// feature that brings the state names it: the others need that one.
pub const State = enum { sse, avx, avx512, tiles };

/// The words of CPUID that say a feature, by leaf and register: SDM volume 2A, CPUID.
pub const X86Word = enum {
    /// Leaf 01H, ECX.
    leaf1_ecx,
    /// Leaf 07H, subleaf 0, EBX.
    leaf7_ebx,
    /// Leaf 07H, subleaf 0, ECX.
    leaf7_ecx,
    /// Leaf 07H, subleaf 0, EDX.
    leaf7_edx,
    /// Leaf 07H, subleaf 1, EAX.
    leaf7_1_eax,
    /// Leaf 07H, subleaf 1, EDX.
    leaf7_1_edx,
    /// Leaf 8000_0001H, ECX.
    extended1_ecx,
};

/// An x86-64 feature: `target` is what a module is built with to use it, `bit` where CPUID says
/// it (null for a group, which is had when all it needs is).
pub const X86Row = struct {
    feature: Feature,
    target: []const X86,
    bit: ?struct { X86Word, u5 } = null,
    state: State = .sse,
    needs: []const Feature = &.{},
};

/// The x86-64 features.
pub const x86 = [_]X86Row{
    .{ .feature = .x86_sse3, .target = &.{.sse3}, .bit = .{ .leaf1_ecx, 0 } },
    .{ .feature = .x86_ssse3, .target = &.{.ssse3}, .bit = .{ .leaf1_ecx, 9 }, .needs = &.{.x86_sse3} },
    .{ .feature = .x86_sse41, .target = &.{.sse4_1}, .bit = .{ .leaf1_ecx, 19 }, .needs = &.{.x86_ssse3} },
    .{ .feature = .x86_sse42, .target = &.{.sse4_2}, .bit = .{ .leaf1_ecx, 20 }, .needs = &.{.x86_sse41} },
    .{ .feature = .x86_popcnt, .target = &.{.popcnt}, .bit = .{ .leaf1_ecx, 23 } },
    .{ .feature = .x86_movbe, .target = &.{.movbe}, .bit = .{ .leaf1_ecx, 22 } },
    .{ .feature = .x86_cx16, .target = &.{.cx16}, .bit = .{ .leaf1_ecx, 13 } },
    .{ .feature = .x86_sahf, .target = &.{.sahf}, .bit = .{ .extended1_ecx, 0 } },
    .{ .feature = .x86_rdrand, .target = &.{.rdrnd}, .bit = .{ .leaf1_ecx, 30 } },
    .{ .feature = .x86_rdseed, .target = &.{.rdseed}, .bit = .{ .leaf7_ebx, 18 } },
    .{ .feature = .x86_pclmul, .target = &.{ .pclmul, .sse4_1 }, .bit = .{ .leaf1_ecx, 1 }, .needs = &.{.x86_sse41} },
    .{ .feature = .x86_aes, .target = &.{.aes}, .bit = .{ .leaf1_ecx, 25 } },
    .{ .feature = .x86_sha, .target = &.{.sha}, .bit = .{ .leaf7_ebx, 29 } },
    .{ .feature = .x86_gfni, .target = &.{.gfni}, .bit = .{ .leaf7_ecx, 8 } },
    .{ .feature = .x86_lzcnt, .target = &.{.lzcnt}, .bit = .{ .extended1_ecx, 5 } },
    .{ .feature = .x86_bmi1, .target = &.{.bmi}, .bit = .{ .leaf7_ebx, 3 } },
    .{ .feature = .x86_bmi2, .target = &.{.bmi2}, .bit = .{ .leaf7_ebx, 8 } },
    .{ .feature = .x86_adx, .target = &.{.adx}, .bit = .{ .leaf7_ebx, 19 } },
    .{ .feature = .x86_bmi2_adx, .target = &.{ .bmi2, .adx }, .needs = &.{ .x86_bmi2, .x86_adx } },
    .{ .feature = .x86_avx, .target = &.{.avx}, .bit = .{ .leaf1_ecx, 28 }, .state = .avx, .needs = &.{.x86_sse42} },
    .{ .feature = .x86_fma, .target = &.{.fma}, .bit = .{ .leaf1_ecx, 12 }, .needs = &.{.x86_avx} },
    .{ .feature = .x86_f16c, .target = &.{.f16c}, .bit = .{ .leaf1_ecx, 29 }, .needs = &.{.x86_avx} },
    .{ .feature = .x86_avx2, .target = &.{.avx2}, .bit = .{ .leaf7_ebx, 5 }, .needs = &.{.x86_avx} },
    .{ .feature = .x86_vaes, .target = &.{ .avx2, .vaes }, .bit = .{ .leaf7_ecx, 9 }, .needs = &.{ .x86_avx2, .x86_aes } },
    .{ .feature = .x86_vpclmul, .target = &.{ .avx2, .vpclmulqdq }, .bit = .{ .leaf7_ecx, 10 }, .needs = &.{ .x86_avx2, .x86_pclmul } },
    .{ .feature = .x86_avxvnni, .target = &.{.avxvnni}, .bit = .{ .leaf7_1_eax, 4 }, .needs = &.{.x86_avx2} },
    .{ .feature = .x86_avxifma, .target = &.{.avxifma}, .bit = .{ .leaf7_1_eax, 23 }, .needs = &.{.x86_avx2} },
    .{ .feature = .x86_avxvnniint8, .target = &.{.avxvnniint8}, .bit = .{ .leaf7_1_edx, 4 }, .needs = &.{.x86_avx2} },
    .{ .feature = .x86_avxvnniint16, .target = &.{.avxvnniint16}, .bit = .{ .leaf7_1_edx, 10 }, .needs = &.{.x86_avx2} },
    .{ .feature = .x86_avxneconvert, .target = &.{.avxneconvert}, .bit = .{ .leaf7_1_edx, 5 }, .needs = &.{.x86_avx2} },
    .{ .feature = .x86_sha512, .target = &.{.sha512}, .bit = .{ .leaf7_1_eax, 0 }, .needs = &.{.x86_avx2} },
    .{ .feature = .x86_sm3, .target = &.{.sm3}, .bit = .{ .leaf7_1_eax, 1 }, .needs = &.{.x86_avx} },
    .{ .feature = .x86_sm4, .target = &.{.sm4}, .bit = .{ .leaf7_1_eax, 2 }, .needs = &.{.x86_avx2} },
    .{ .feature = .x86_avx512f, .target = &.{.avx512f}, .bit = .{ .leaf7_ebx, 16 }, .state = .avx512, .needs = &.{ .x86_avx2, .x86_fma, .x86_f16c } },
    .{ .feature = .x86_avx512cd, .target = &.{.avx512cd}, .bit = .{ .leaf7_ebx, 28 }, .needs = &.{.x86_avx512f} },
    .{ .feature = .x86_avx512bw, .target = &.{.avx512bw}, .bit = .{ .leaf7_ebx, 30 }, .needs = &.{.x86_avx512f} },
    .{ .feature = .x86_avx512dq, .target = &.{.avx512dq}, .bit = .{ .leaf7_ebx, 17 }, .needs = &.{.x86_avx512f} },
    .{ .feature = .x86_avx512vl, .target = &.{.avx512vl}, .bit = .{ .leaf7_ebx, 31 }, .needs = &.{.x86_avx512f} },
    .{ .feature = .x86_avx512ifma, .target = &.{.avx512ifma}, .bit = .{ .leaf7_ebx, 21 }, .needs = &.{.x86_avx512f} },
    .{ .feature = .x86_avx512vbmi, .target = &.{.avx512vbmi}, .bit = .{ .leaf7_ecx, 1 }, .needs = &.{.x86_avx512bw} },
    .{ .feature = .x86_avx512vbmi2, .target = &.{.avx512vbmi2}, .bit = .{ .leaf7_ecx, 6 }, .needs = &.{.x86_avx512bw} },
    .{ .feature = .x86_avx512vnni, .target = &.{.avx512vnni}, .bit = .{ .leaf7_ecx, 11 }, .needs = &.{.x86_avx512f} },
    .{ .feature = .x86_avx512bitalg, .target = &.{.avx512bitalg}, .bit = .{ .leaf7_ecx, 12 }, .needs = &.{.x86_avx512bw} },
    .{ .feature = .x86_avx512vpopcntdq, .target = &.{.avx512vpopcntdq}, .bit = .{ .leaf7_ecx, 14 }, .needs = &.{.x86_avx512f} },
    .{ .feature = .x86_avx512bf16, .target = &.{.avx512bf16}, .bit = .{ .leaf7_1_eax, 5 }, .needs = &.{.x86_avx512bw} },
    .{ .feature = .x86_avx512fp16, .target = &.{.avx512fp16}, .bit = .{ .leaf7_edx, 23 }, .needs = &.{.x86_avx512bw} },
    .{ .feature = .x86_avx512vp2intersect, .target = &.{.avx512vp2intersect}, .bit = .{ .leaf7_edx, 8 }, .needs = &.{.x86_avx512f} },
    .{ .feature = .x86_amx_tile, .target = &.{.amx_tile}, .bit = .{ .leaf7_edx, 24 }, .state = .tiles },
    .{ .feature = .x86_amx_int8, .target = &.{.amx_int8}, .bit = .{ .leaf7_edx, 25 }, .needs = &.{.x86_amx_tile} },
    .{ .feature = .x86_amx_bf16, .target = &.{.amx_bf16}, .bit = .{ .leaf7_edx, 22 }, .needs = &.{.x86_amx_tile} },
    .{ .feature = .x86_amx_fp16, .target = &.{.amx_fp16}, .bit = .{ .leaf7_1_eax, 21 }, .needs = &.{.x86_amx_tile} },
    .{ .feature = .x86_amx_complex, .target = &.{.amx_complex}, .bit = .{ .leaf7_1_edx, 8 }, .needs = &.{.x86_amx_tile} },
    // The levels, x86-64 psABI, section 3.1.1, table 3.1. OSXSAVE, which v3 names, is AVX's own.
    .{ .feature = .x86_v2, .target = &.{ .sse4_2, .popcnt, .cx16, .sahf }, .needs = &.{ .x86_sse42, .x86_popcnt, .x86_cx16, .x86_sahf } },
    .{ .feature = .x86_v3, .target = &.{ .sse4_2, .popcnt, .cx16, .sahf, .avx2, .fma, .f16c, .bmi, .bmi2, .lzcnt, .movbe }, .needs = &.{ .x86_v2, .x86_avx2, .x86_fma, .x86_f16c, .x86_bmi1, .x86_bmi2, .x86_lzcnt, .x86_movbe } },
    .{ .feature = .x86_v4, .target = &.{ .sse4_2, .popcnt, .cx16, .sahf, .avx2, .fma, .f16c, .bmi, .bmi2, .lzcnt, .movbe, .avx512f, .avx512bw, .avx512cd, .avx512dq, .avx512vl }, .needs = &.{ .x86_v3, .x86_avx512f, .x86_avx512bw, .x86_avx512cd, .x86_avx512dq, .x86_avx512vl } },
};

/// An AArch64 feature: the bits of `AT_HWCAP` and `AT_HWCAP2` that must all be set, Darwin's name
/// for it, and the Windows processor features any one of which says it. A system with none of its
/// own cannot answer for the feature, and there only the target's guarantee gives it.
pub const ArmRow = struct {
    feature: Feature,
    target: []const Aarch64,
    hwcap: u64 = 0,
    hwcap2: u64 = 0,
    darwin: ?[:0]const u8 = null,
    windows: []const WindowsFeature = &.{},
    needs: []const Feature = &.{},
};

fn bit(at: u6) u64 {
    return @as(u64, 1) << at;
}

/// The AArch64 features. `AT_HWCAP`'s SVE bit and `AT_HWCAP2`'s SME one are set only by a kernel
/// that saves that state (Documentation/arch/arm64/sve.rst and sme.rst), as Darwin's FEAT_SME is.
pub const arm = [_]ArmRow{
    .{ .feature = .arm_crc, .target = &.{.crc}, .hwcap = bit(7), .darwin = "hw.optional.armv8_crc32", .windows = &.{.ARM_V8_CRC32_INSTRUCTIONS_AVAILABLE} },
    // LLVM's `aes` holds both AES and PMULL (FEAT_AES and FEAT_PMULL), and Windows has one flag
    // for the cryptographic extension: AES, PMULL, SHA-1 and SHA-256.
    .{ .feature = .arm_aes, .target = &.{.aes}, .hwcap = bit(3), .darwin = "hw.optional.arm.FEAT_AES", .windows = &.{.ARM_V8_CRYPTO_INSTRUCTIONS_AVAILABLE} },
    .{ .feature = .arm_pmull, .target = &.{.aes}, .hwcap = bit(4), .darwin = "hw.optional.arm.FEAT_PMULL", .windows = &.{.ARM_V8_CRYPTO_INSTRUCTIONS_AVAILABLE}, .needs = &.{.arm_aes} },
    // LLVM's `sha2` holds both SHA-1 and SHA-256 (FEAT_SHA1 and FEAT_SHA256).
    .{ .feature = .arm_sha1, .target = &.{.sha2}, .hwcap = bit(5), .darwin = "hw.optional.arm.FEAT_SHA1", .windows = &.{.ARM_V8_CRYPTO_INSTRUCTIONS_AVAILABLE} },
    .{ .feature = .arm_sha2, .target = &.{.sha2}, .hwcap = bit(6), .darwin = "hw.optional.arm.FEAT_SHA256", .windows = &.{.ARM_V8_CRYPTO_INSTRUCTIONS_AVAILABLE} },
    // LLVM's `sha3` holds both FEAT_SHA3 and FEAT_SHA512.
    .{ .feature = .arm_sha3, .target = &.{.sha3}, .hwcap = bit(17), .darwin = "hw.optional.arm.FEAT_SHA3", .windows = &.{.ARM_SHA3_INSTRUCTIONS_AVAILABLE}, .needs = &.{.arm_sha2} },
    .{ .feature = .arm_sha512, .target = &.{.sha3}, .hwcap = bit(21), .darwin = "hw.optional.arm.FEAT_SHA512", .windows = &.{.ARM_SHA512_INSTRUCTIONS_AVAILABLE}, .needs = &.{.arm_sha2} },
    // LLVM's `sm4` holds both FEAT_SM3 and FEAT_SM4.
    .{ .feature = .arm_sm3, .target = &.{.sm4}, .hwcap = bit(18) },
    .{ .feature = .arm_sm4, .target = &.{.sm4}, .hwcap = bit(19) },
    .{ .feature = .arm_dotprod, .target = &.{.dotprod}, .hwcap = bit(20), .darwin = "hw.optional.arm.FEAT_DotProd", .windows = &.{.ARM_V82_DP_INSTRUCTIONS_AVAILABLE} },
    .{ .feature = .arm_lse, .target = &.{.lse}, .hwcap = bit(8), .darwin = "hw.optional.arm.FEAT_LSE", .windows = &.{.ARM_V81_ATOMIC_INSTRUCTIONS_AVAILABLE} },
    .{ .feature = .arm_lse2, .target = &.{.lse2}, .hwcap = bit(25), .darwin = "hw.optional.arm.FEAT_LSE2", .windows = &.{.ARM_LSE2_AVAILABLE} },
    .{ .feature = .arm_lse128, .target = &.{.lse128}, .hwcap2 = bit(47), .needs = &.{.arm_lse} },
    .{ .feature = .arm_rcpc, .target = &.{.rcpc}, .hwcap = bit(15), .darwin = "hw.optional.arm.FEAT_LRCPC", .windows = &.{.ARM_V83_LRCPC_INSTRUCTIONS_AVAILABLE} },
    .{ .feature = .arm_rcpc2, .target = &.{.rcpc_immo}, .hwcap = bit(26), .darwin = "hw.optional.arm.FEAT_LRCPC2", .needs = &.{.arm_rcpc} },
    .{ .feature = .arm_rcpc3, .target = &.{.rcpc3}, .hwcap2 = bit(46), .needs = &.{.arm_rcpc2} },
    .{ .feature = .arm_rdm, .target = &.{.rdm}, .hwcap = bit(12), .darwin = "hw.optional.arm.FEAT_RDM" },
    // The scalar half (FPHP) and the vector one (ASIMDHP). FEAT_SVE is only in a processor with
    // FEAT_FP16, and Windows had a flag for SVE before one for FP16.
    .{ .feature = .arm_fp16, .target = &.{.fullfp16}, .hwcap = bit(9) | bit(10), .darwin = "hw.optional.arm.FEAT_FP16", .windows = &.{ .ARM_V82_FP16_INSTRUCTIONS_AVAILABLE, .ARM_SVE_INSTRUCTIONS_AVAILABLE } },
    .{ .feature = .arm_fhm, .target = &.{.fp16fml}, .hwcap = bit(23), .darwin = "hw.optional.arm.FEAT_FHM", .needs = &.{.arm_fp16} },
    .{ .feature = .arm_bf16, .target = &.{.bf16}, .hwcap2 = bit(14), .darwin = "hw.optional.arm.FEAT_BF16", .windows = &.{.ARM_V86_BF16_INSTRUCTIONS_AVAILABLE} },
    .{ .feature = .arm_i8mm, .target = &.{.i8mm}, .hwcap2 = bit(13), .darwin = "hw.optional.arm.FEAT_I8MM", .windows = &.{.ARM_V82_I8MM_INSTRUCTIONS_AVAILABLE} },
    .{ .feature = .arm_fcma, .target = &.{.complxnum}, .hwcap = bit(14), .darwin = "hw.optional.arm.FEAT_FCMA" },
    .{ .feature = .arm_jscvt, .target = &.{.jsconv}, .hwcap = bit(13), .darwin = "hw.optional.arm.FEAT_JSCVT", .windows = &.{.ARM_V83_JSCVT_INSTRUCTIONS_AVAILABLE} },
    .{ .feature = .arm_frintts, .target = &.{.fptoint}, .hwcap2 = bit(8), .darwin = "hw.optional.arm.FEAT_FRINTTS" },
    .{ .feature = .arm_flagm, .target = &.{.flagm}, .hwcap = bit(27), .darwin = "hw.optional.arm.FEAT_FlagM" },
    .{ .feature = .arm_flagm2, .target = &.{.altnzcv}, .hwcap2 = bit(7), .darwin = "hw.optional.arm.FEAT_FlagM2", .needs = &.{.arm_flagm} },
    .{ .feature = .arm_dit, .target = &.{.dit}, .hwcap = bit(24), .darwin = "hw.optional.arm.FEAT_DIT" },
    .{ .feature = .arm_rng, .target = &.{.rand}, .hwcap2 = bit(16) },
    .{ .feature = .arm_cssc, .target = &.{.cssc}, .hwcap2 = bit(34), .darwin = "hw.optional.arm.FEAT_CSSC" },
    .{ .feature = .arm_mops, .target = &.{.mops}, .hwcap2 = bit(43) },
    .{ .feature = .arm_sve, .target = &.{.sve}, .hwcap = bit(22), .windows = &.{.ARM_SVE_INSTRUCTIONS_AVAILABLE}, .needs = &.{.arm_fp16} },
    .{ .feature = .arm_sve2, .target = &.{.sve2}, .hwcap2 = bit(1), .windows = &.{.ARM_SVE2_INSTRUCTIONS_AVAILABLE}, .needs = &.{.arm_sve} },
    .{ .feature = .arm_sve2p1, .target = &.{.sve2p1}, .hwcap2 = bit(36), .windows = &.{.ARM_SVE2_1_INSTRUCTIONS_AVAILABLE}, .needs = &.{.arm_sve2} },
    // LLVM's `sve_aes` holds both FEAT_SVE_AES and FEAT_SVE_PMULL128, and gives neither SVE2 itself.
    .{ .feature = .arm_sve_aes, .target = &.{ .sve2, .sve_aes }, .hwcap2 = bit(2), .windows = &.{.ARM_SVE_AES_INSTRUCTIONS_AVAILABLE}, .needs = &.{ .arm_sve2, .arm_aes } },
    .{ .feature = .arm_sve_pmull128, .target = &.{ .sve2, .sve_aes }, .hwcap2 = bit(3), .windows = &.{.ARM_SVE_PMULL128_INSTRUCTIONS_AVAILABLE}, .needs = &.{.arm_sve_aes} },
    .{ .feature = .arm_sve_bitperm, .target = &.{ .sve2, .sve_bitperm }, .hwcap2 = bit(4), .windows = &.{.ARM_SVE_BITPERM_INSTRUCTIONS_AVAILABLE}, .needs = &.{.arm_sve2} },
    .{ .feature = .arm_sve_sha3, .target = &.{ .sve2, .sve_sha3 }, .hwcap2 = bit(5), .windows = &.{.ARM_SVE_SHA3_INSTRUCTIONS_AVAILABLE}, .needs = &.{ .arm_sve2, .arm_sha3 } },
    .{ .feature = .arm_sve_sm4, .target = &.{ .sve2, .sve_sm4 }, .hwcap2 = bit(6), .windows = &.{.ARM_SVE_SM4_INSTRUCTIONS_AVAILABLE}, .needs = &.{ .arm_sve2, .arm_sm4 } },
    .{ .feature = .arm_sve_f32mm, .target = &.{.f32mm}, .hwcap2 = bit(10), .windows = &.{.ARM_SVE_F32MM_INSTRUCTIONS_AVAILABLE}, .needs = &.{.arm_sve} },
    .{ .feature = .arm_sve_f64mm, .target = &.{.f64mm}, .hwcap2 = bit(11), .windows = &.{.ARM_SVE_F64MM_INSTRUCTIONS_AVAILABLE}, .needs = &.{.arm_sve} },
    .{ .feature = .arm_sme, .target = &.{.sme}, .hwcap2 = bit(23), .darwin = "hw.optional.arm.FEAT_SME", .windows = &.{.ARM_SME_INSTRUCTIONS_AVAILABLE}, .needs = &.{ .arm_fp16, .arm_bf16 } },
    .{ .feature = .arm_sme2, .target = &.{.sme2}, .hwcap2 = bit(37), .darwin = "hw.optional.arm.FEAT_SME2", .windows = &.{.ARM_SME2_INSTRUCTIONS_AVAILABLE}, .needs = &.{.arm_sme} },
    .{ .feature = .arm_sme2p1, .target = &.{.sme2p1}, .hwcap2 = bit(38), .darwin = "hw.optional.arm.FEAT_SME2p1", .windows = &.{.ARM_SME2_1_INSTRUCTIONS_AVAILABLE}, .needs = &.{.arm_sme2} },
    .{ .feature = .arm_sme_f64f64, .target = &.{.sme_f64f64}, .hwcap2 = bit(25), .darwin = "hw.optional.arm.FEAT_SME_F64F64", .windows = &.{.ARM_SME_F64F64_INSTRUCTIONS_AVAILABLE}, .needs = &.{.arm_sme} },
    .{ .feature = .arm_sme_i16i64, .target = &.{.sme_i16i64}, .hwcap2 = bit(24), .darwin = "hw.optional.arm.FEAT_SME_I16I64", .windows = &.{.ARM_SME_I16I64_INSTRUCTIONS_AVAILABLE}, .needs = &.{.arm_sme} },
    .{ .feature = .arm_sme_fa64, .target = &.{.sme_fa64}, .hwcap2 = bit(30), .windows = &.{.ARM_SME_FA64_INSTRUCTIONS_AVAILABLE}, .needs = &.{ .arm_sme, .arm_sve2 } },
};

/// A RISC-V feature: its bit in riscv_hwprobe's `RISCV_HWPROBE_KEY_IMA_EXT_0`.
pub const RiscvRow = struct {
    feature: Feature,
    target: []const Riscv,
    ima_ext_0: u64,
    needs: []const Feature = &.{},
};

/// The RISC-V features. Those on vectors need V whole: a processor with an embedded subset of it
/// (Zve) is not said to have them.
pub const riscv = [_]RiscvRow{
    .{ .feature = .riscv_v, .target = &.{.v}, .ima_ext_0 = bit(2) },
    .{ .feature = .riscv_zba, .target = &.{.zba}, .ima_ext_0 = bit(3) },
    .{ .feature = .riscv_zbb, .target = &.{.zbb}, .ima_ext_0 = bit(4) },
    .{ .feature = .riscv_zbs, .target = &.{.zbs}, .ima_ext_0 = bit(5) },
    .{ .feature = .riscv_zbc, .target = &.{.zbc}, .ima_ext_0 = bit(7) },
    .{ .feature = .riscv_zbkb, .target = &.{.zbkb}, .ima_ext_0 = bit(8) },
    .{ .feature = .riscv_zbkc, .target = &.{.zbkc}, .ima_ext_0 = bit(9) },
    .{ .feature = .riscv_zbkx, .target = &.{.zbkx}, .ima_ext_0 = bit(10) },
    .{ .feature = .riscv_zknd, .target = &.{.zknd}, .ima_ext_0 = bit(11) },
    .{ .feature = .riscv_zkne, .target = &.{.zkne}, .ima_ext_0 = bit(12) },
    .{ .feature = .riscv_zknh, .target = &.{.zknh}, .ima_ext_0 = bit(13) },
    .{ .feature = .riscv_zksed, .target = &.{.zksed}, .ima_ext_0 = bit(14) },
    .{ .feature = .riscv_zksh, .target = &.{.zksh}, .ima_ext_0 = bit(15) },
    .{ .feature = .riscv_zfhmin, .target = &.{.zfhmin}, .ima_ext_0 = bit(28) },
    .{ .feature = .riscv_zfh, .target = &.{.zfh}, .ima_ext_0 = bit(27), .needs = &.{.riscv_zfhmin} },
    .{ .feature = .riscv_zfa, .target = &.{.zfa}, .ima_ext_0 = bit(32) },
    .{ .feature = .riscv_zicond, .target = &.{.zicond}, .ima_ext_0 = bit(35) },
    .{ .feature = .riscv_zacas, .target = &.{.zacas}, .ima_ext_0 = bit(34) },
    .{ .feature = .riscv_zvfh, .target = &.{ .v, .zvfh }, .ima_ext_0 = bit(30), .needs = &.{ .riscv_v, .riscv_zfhmin } },
    .{ .feature = .riscv_zvkb, .target = &.{ .v, .zvkb }, .ima_ext_0 = bit(19), .needs = &.{.riscv_v} },
    .{ .feature = .riscv_zvbb, .target = &.{ .v, .zvbb }, .ima_ext_0 = bit(17), .needs = &.{.riscv_zvkb} },
    .{ .feature = .riscv_zvbc, .target = &.{ .v, .zvbc }, .ima_ext_0 = bit(18), .needs = &.{.riscv_v} },
    .{ .feature = .riscv_zvkg, .target = &.{ .v, .zvkg }, .ima_ext_0 = bit(20), .needs = &.{.riscv_v} },
    .{ .feature = .riscv_zvkned, .target = &.{ .v, .zvkned }, .ima_ext_0 = bit(21), .needs = &.{.riscv_v} },
    .{ .feature = .riscv_zvknha, .target = &.{ .v, .zvknha }, .ima_ext_0 = bit(22), .needs = &.{.riscv_v} },
    .{ .feature = .riscv_zvknhb, .target = &.{ .v, .zvknhb }, .ima_ext_0 = bit(23), .needs = &.{.riscv_v} },
    .{ .feature = .riscv_zvksed, .target = &.{ .v, .zvksed }, .ima_ext_0 = bit(24), .needs = &.{.riscv_v} },
    .{ .feature = .riscv_zvksh, .target = &.{ .v, .zvksh }, .ima_ext_0 = bit(25), .needs = &.{.riscv_v} },
};

comptime {
    // Every feature stands in one table, once, and says where it is read: a row without a bit
    // would be had everywhere.
    @setEvalBranchQuota(20_000);
    var rows: [count]u8 = @splat(0);
    for (x86) |row| rows[@backingInt(row.feature)] += if (row.bit != null or row.needs.len > 1) 1 else 0;
    for (arm) |row| rows[@backingInt(row.feature)] += if (row.hwcap | row.hwcap2 != 0) 1 else 0;
    for (riscv) |row| rows[@backingInt(row.feature)] += if (row.ima_ext_0 != 0) 1 else 0;
    for (rows, 0..) |times, at| {
        if (times != 1) @compileError("the table has " ++ @tagName(std.enums.values(Feature)[at]) ++ " not exactly once");
    }
}

/// What each feature needs, by its number.
const needed: [count][]const Feature = blk: {
    @setEvalBranchQuota(20_000);
    var all: [count][]const Feature = undefined;
    for (x86) |row| all[@backingInt(row.feature)] = row.needs;
    for (arm) |row| all[@backingInt(row.feature)] = row.needs;
    for (riscv) |row| all[@backingInt(row.feature)] = row.needs;
    break :blk all;
};

/// The features `feature` cannot be used without, those they need in turn left out. A module
/// built with a feature is compiled with these too, so the processor must have them all.
pub fn needs(feature: Feature) []const Feature {
    return needed[@backingInt(feature)];
}

/// `set` without every feature that lacks one it needs, in the set itself or in turn.
pub fn settle(set: Set) Set {
    var settled = set;
    var changed = true;
    while (changed) {
        changed = false;
        for (std.enums.values(Feature)) |feature| {
            if (!settled.contains(feature)) continue;
            for (needs(feature)) |need| {
                if (settled.contains(need)) continue;
                settled.remove(feature);
                changed = true;
                break;
            }
        }
    }
    return settled;
}

/// `set` and every feature that needs one of it, directly or in turn.
pub fn dependents(set: Set) Set {
    var all = set;
    var changed = true;
    while (changed) {
        changed = false;
        for (std.enums.values(Feature)) |feature| {
            if (all.contains(feature)) continue;
            for (needs(feature)) |need| {
                if (!all.contains(need)) continue;
                all.insert(feature);
                changed = true;
                break;
            }
        }
    }
    return all;
}
