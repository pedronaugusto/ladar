# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/), and versions
follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Changed

- Developed on preflight 0.28.0.

## [0.2.0] - 2026-12-29

### Breaking

- `ladar.Feature` has 114 new members and is an `enum(u8)`, where it was an `enum(u5)`; its members' numbers changed.
- `ladar.Set`, the type of `ladar.guaranteed` and of what `ladar.features` returns, holds a bit for each of them, in an
  array of words where it was one integer.

### Added

- The rest of x86-64's everyday features: SSE3, SSE4.1, POPCNT, MOVBE, CMPXCHG16B, LAHF and SAHF, RDRAND, RDSEED,
  LZCNT, BMI1, BMI2 and ADX apart, AVX, FMA, F16C, VAES, GFNI, the VEX forms of VNNI, IFMA and NE-CONVERT, SHA-512, SM3
  and SM4.
- AVX-512, fourteen features of it, had only where the operating system saves its registers.
- AMX: `x86_amx_tile`, `x86_amx_int8`, `x86_amx_bf16`, `x86_amx_fp16` and `x86_amx_complex`, and `ladar.allowTiles`,
  which asks Linux or Windows for the tiles a process has only then.
- The x86-64 levels v2, v3 and v4 as the features `x86_v2`, `x86_v3` and `x86_v4`.
- The rest of AArch64's: SHA-512, SM3, SM4, atomics, RCpc, RDM, half precision, BF16, I8MM, FCMA, JSCVT, FRINTTS,
  FlagM, DIT, RNG, CSSC, MOPS, SVE and SVE2 with their extensions, SME and SME2 with theirs.
- RISC-V on Linux: vectors, bit manipulation, scalar and vector cryptography, half precision, Zfa, Zicond and Zacas.
- `ladar.turnOff` takes features away for the whole process, with everything that needs one, and `ladar.TurnedOff` says
  what went and gives it back: to test what stands in for a kernel, or to run a program without one.
- `ladar.processor` says which processor this is, by its maker's numbers (`ladar.Identity`) and the name it is sold
  under, and `ladar.caches` its caches (`ladar.Caches`, `ladar.Cache`) with size, line and ways.
- AArch64 features are detected on FreeBSD and OpenBSD, in a program that links libc.

### Changed

- A feature is had only where all that a module built with it may be compiled to is had too: AVX2 needs the AVX bit,
  PMULL the AES one, FEAT_SHA3 the SHA-256 one.
- Requires Zig 0.17.1 (`minimum_zig_version`).
- Every name a module exports has a doc comment.
- Pins aegis 0.7.0.

## [0.1.3] - 2026-12-25

### Changed

- Pins aegis 0.6.0.

### Fixed

- A program that links libc on AArch64 Linux detects its CPU's features: `AT_HWCAP` is read with libc's `getauxval`
  there, and with std's where libc is not linked. The tests run both ways on Linux.
- `arm_sha3` is detected on Windows: ladar asks kernel32's `IsProcessorFeaturePresent`, which answers for every
  feature number, `ARM_SHA3_INSTRUCTIONS_AVAILABLE`'s 64 included.
- `has` and `available` are comptime-known to their caller wherever the target settles them, as the README says: in
  `if (ladar.has(f)) return kernel();` the kernel is not analysed on a target that cannot have `f`, and needs no
  `comptime ladar.available(f)` around it. Both are inline functions now.

## [0.1.2] - 2026-12-20

### Changed

- Development on preflight 0.23.1, the workflow generated for it; `site` in ci/preflight.json says what the package
  is in a release's `site.json`.
- The development build pins shakedown 0.8.0, its release, where it pinned commit fc6717c.
- Development on preflight 0.21.1, the workflow generated for it. The consumer check no longer lists its packages by
  hand (`.packages`, gone in preflight 0.21): its build reads what a fetch of the package brings from its manifest.
- Follows Zig 0.17's deprecations: `builtin.cpu` and `builtin.os` through `builtin.target`. Behaviour is unchanged.
- Pins aegis 0.5.1.

## [0.1.1] - 2026-11-27

### Changed

- Pins aegis 0.5.0.

## [0.1.0] - 2026-11-22

### Added

- `arm_sha1`, AArch64's SHA-1 instructions (FEAT_SHA1): `hw.optional.arm.FEAT_SHA1` on Darwin, `AT_HWCAP` bit 5 on Linux, the cryptographic flag on Windows, and guaranteed where the target has LLVM's `sha2`. relic's SHA-1 asks ladar, where it read the processor itself.
- The `ladar` module: `Feature`, a closed list of instruction-set extensions per architecture (AArch64's CRC32,
  PMULL, AES, SHA-1, SHA-256, SHA3 and DotProd; x86-64's SSSE3, SSE4.2, PCLMULQDQ, AES-NI, AVX2, VPCLMULQDQ, BMI2 with ADX,
  and SHA); `guaranteed`, the target's at compile time; `has`, comptime-true where guaranteed and comptime-false where
  neither guaranteed nor detectable, else detected once per process; `available`, whether a kernel for a feature is
  worth building on the target; and `features`. Detection by `sysctlbyname` on Darwin, the auxiliary vector on Linux,
  `IsProcessorFeaturePresent` on Windows, and CPUID with XGETBV on x86-64.
- CPUID's and `AT_HWCAP`'s words decoded by pure functions, tested against the README's feature table on any words
  (seeded, and a fuzz target under Zig's fuzzer); XGETBV runs only where OSXSAVE says the operating system enabled it.
- A usage example (`examples/usage.zig`), built and run with the tests, from which the README's blocks are generated.
- `docs/design.md`.

### Changed

- ladar's own development holds it to the family's policy: `"policy": "family"` in ci/preflight.json, beside the hardened profile ci/workflow.json already declares; the hardened and hardened-tsan legs pass. `zig build check-consumer` builds ci/consumer.zig as a project that depends on ladar alone would, and runs among the gate's extra checks.
- The development build pins preflight ci-standard 9c18016 and shakedown b99b768, the family's target, where it pinned preflight f991816 and shakedown 327bc61; ci.yml regenerated (`bay dev generate`).
- Pins aegis f52eabe (the aegis line, with `Id.raws`), the one aegis the family moves to together; the development build pins preflight ci-standard f991816 and shakedown 327bc61, whose fuzz runner takes the options preflight passes it; ci.yml regenerated (`bay generate`).
- Pins aegis dc3ed602, still 0.2.4: additive commits after 3c0b13e (the role declarations a linter reads, `lint_rules`; `eql` and `compare` on the checked integers; Duration's ratio, mod, negate and abs), the aegis the development build's preflight selects. Nothing ladar calls changed.
- glint 0.8: the calls past std's checked layer (CPUID, XGETBV, sysctl, the auxiliary vector, Windows' processor features) are `src/system.zig`, ladar's one P007 seam, each with what its caller must hold; `cpu.zig` decides from their answers.
- Pins aegis 0.4.0.
