# Architecture

ladar answers one question: which instruction-set extensions does the CPU running this program have, for kernels
that need more than the target's baseline. Its runtime closure is ladar → aegis → std. It holds no kernels and
exports no build helper; it does no I/O beyond the operating system's own queries and
Linux's files on the caches, which it reads through the caller's `Io`.

This describes the implementation in this repository. Change it with the code when a feature, a detection or a
rule changes.

**A package of its own.** Its users sit in unrelated domains (checksums in warp, regex prefilters in spectra, TLS in
cloak), and none should pull another's package for a CPU query; so the query is one small package on std and aegis.

## Module

One module, `ladar`, root `src/cpu.zig`, importing aegis alone (for `Atomic`). Every user imports this one module,
so a process has one detection cell. Five files, each importing only those before it:

- `src/table.zig`: every feature once, with what a module is built with to use it, where each system says it, and what
  else it needs. It is data, and two walks over it: `settle` drops a feature that lacks one it needs, `dependents`
  finds all that need one.
- `src/decode.zig`: each system's words to a set of features, by the table. Pure, and compiled for every target.
- `src/system.zig`: the raw questions, each one call past std, deciding nothing.
- `src/processor.zig`: which processor this is, and its caches.
- `src/cpu.zig`: which answers this target can have at all, the detection cell, and what users call.

What users call:

- `Feature`, `Set` (an `EnumSet`); `guaranteed`, the target's set at compile time, from `builtin.target.cpu`.
- `has(comptime f)`: comptime-true where guaranteed (no load, no check: the caller enters the kernel directly);
  comptime-false where neither guaranteed nor detectable (the kernel is never referenced, so it need not even be
  built); else the detected answer. It is an inline function: only from one does a comptime-known answer reach the
  caller's branch.
- `available(comptime f)`: guaranteed or detectable on this target, so a user knows at compile time whether to build
  a kernel module at all.
- `features()`: the whole detected set.
- `turnOff(set)`: features taken away for the whole process, and `restore`d.
- `allowTiles()`: AMX's tiles, asked of the operating system.
- `processor()` and `caches(io)`: the processor's numbers and name, and its caches.

## The detection cell

Detection runs on first use and stores one bit for each feature that is asked for at run time on this target, with
bit 63 set to say it ran. Guaranteed features have no bit, nor those of another architecture, so 63 are enough where
the list has twice as many; more than that on one target is a compile error. The word is 64 bits wide only on the three
architectures with features, all of which have such atomics. Threads racing on first use each detect, and the first to
exchange the empty cell for its word decides; the others take that word. Monotonic ordering suffices: any thread sees
either nothing (and detects) or an answer.

## Turning a feature off

A kernel's stand-in runs only on a CPU without the feature, which the machine that runs the tests may not be. And a
program's owner may have to do without a feature the processor has: a kernel suspected of a fault, a processor that
slows down for AVX-512. `turnOff` clears the features' bits in the one cell, with those of everything that needs them,
so `has` costs what it did: no second word, no flag to look at first.

- It goes for the whole process, as detection does. A setting for a thread or a scope would put a lookup on every `has`.
- It cannot turn a feature on. It only clears bits; `restore` asks the processor and the system again and gives back no
  more than they say, whatever the caller put in the token, and nothing that needs a feature still off.
- What the target guarantees stays: the whole program is compiled with it, and `has` is comptime-true. `kept` names it,
  so a test that must run the stand-in can tell that it did not.
- A kernel chosen earlier and kept in a variable is not looked at again, so a program calls it first.
- ladar reads no environment variable. A library that did would let whoever starts a program choose the code it runs;
  a program that wants that reads its own setting and calls `turnOff`.

A race with first use is settled by the cell: whoever detects exchanges only an empty cell, so a late detection never
brings back what was turned off.

## One table

A feature was once a line in five places: the enum, the target's guarantee, a decoder for each system, the README and
the tests. With over a hundred that cannot be kept right by eye, so all but the last two are one row of
`src/table.zig`. The columns are the sources' own names and numbers:

- x86-64: CPUID's bits, Intel SDM volume 2A, CPUID; leaf 8000_0001H also AMD APM volume 3, appendix E.4.2. State:
  XCR0, SDM volume 1, section 13.3. Levels: the x86-64 psABI, table 3.1.
- AArch64: `AT_HWCAP` and `AT_HWCAP2` (asm/hwcap.h), whose numbers FreeBSD and OpenBSD keep (machine/elf.h); Darwin's
  `hw.optional.arm.FEAT_*` (arm/cpu_capabilities_public.h); Windows' processor features (winnt.h).
- RISC-V: `RISCV_HWPROBE_KEY_IMA_EXT_0`'s bits (asm/hwprobe.h).

**What a feature needs.** A module built with AVX-512 VNNI is compiled with AVX-512 F, AVX2, FMA and SSE4.2, whether
its author thought of them or not, and a hypervisor may hide any of them. So a feature is had only with all that the
compiler takes it to imply. The row names the direct ones; a test reads the compiler's own dependency table
(`std.Target`) and fails where a row lacks one.

**Groups and levels.** `x86_bmi2_adx` and the levels v2, v3 and v4 are rows without a bit: had when all they need is.
A separate `level()` would be a second way to ask, and one that `available` and a build's choice of modules know
nothing of.

## Detection

- **x86-64**, every operating system. A leaf past leaf 0's EAX, or a subleaf past leaf 7's own, is never asked for: the
  processor answers with another leaf's words. A feature on YMM, ZMM or tile registers needs the state's bits in XCR0
  too, and XGETBV is executed only where OSXSAVE is set (it is an invalid instruction otherwise). Darwin sets XCR0's
  AVX-512 bits only once a thread has used it, and says by `hw.optional.avx512f` that it will.
- **AMX**. XCR0 says the operating system can save the tiles, not that this process may use them: on Linux the first
  tile instruction of a process that did not ask kills it. The process's leave is a question of its own
  (`ARCH_GET_XCOMP_PERM`; Windows' `GetThreadEnabledXStateFeatures`), and a cell of its own, read by the AMX features
  alone. `allowTiles` asks for it, apart from `has`, because it changes the process: every thread's state and every
  signal's frame grow, and a thread whose alternate signal stack is too small makes it fail. AMX is never among the
  guaranteed features on those two systems, even for a target that has it.
- **AArch64**. Darwin: `sysctlbyname`. Linux: `getauxval`, libc's in a program that links libc and std's in one that
  does not. FreeBSD and OpenBSD: libc's `elf_aux_info`, so only in a program that links it. Windows: kernel32's
  `IsProcessorFeaturePresent` (std's function of that name knows only the features numbered below 64), whose one
  cryptographic flag gives AES, PMULL, SHA-1 and SHA-256 together. Linux sets the SVE and SME bits only where it saves
  their state, as Darwin does FEAT_SME. A feature Windows has no flag for (FEAT_RDM, FEAT_FCMA, FEAT_FlagM and others)
  is not known there, and one it has only for SVE is not taken for the plain one.
- **RISC-V**, Linux alone. `riscv_hwprobe` for all processors at once. V needs `AT_HWCAP`'s bit too: the kernel clears
  it where vectors are kept from this process. The vector extensions need V whole; a processor with an embedded subset
  (Zve) is said to have none.
- Any other operating system: the target's guarantees only, no run-time check. Big-endian AArch64 is the same.

The README's tables are the specification.

**256-bit kernels and Zig's own backend.** A 256-bit kernel keeps 32-byte vectors on its stack, which the x86-64 ABI
aligns only to 16 bytes. LLVM realigns such a frame; Zig's own x86-64 backend does not, and a kernel entered from
baseline code would fault on an aligned store. So AVX and all that needs it count as detectable only under LLVM; under
the other backend they are had only where the target guarantees them, so every caller is built with them too.

**Not listed.** APX and AVX10, Zve's subsets of RISC-V's vectors, and the features of 32-bit processors, PowerPC,
LoongArch and s390x: nobody has a kernel for them yet.

## Processor and caches

Two kernels may both run on a processor and one be faster there: a multiplier that suits one core's units, a block
sized to its cache. That is asked of the model and the caches, so ladar gives them, beside `has` and apart from it.

- **Numbers, not names.** A processor is the numbers its maker gives it, in the architecture's own terms: CPUID's maker,
  family and model (with the extended parts added as the manual says), MIDR_EL1's fields, Darwin's CPU family, RISC-V's
  three identity registers. A table from numbers to names of designs is out of date with each new processor, and a
  program compares the numbers. The name the processor is sold under is passed on where it is given, for a report.
- **MIDR_EL1** is a register a program may not read; Linux and the BSDs answer for it and say by a bit of `AT_HWCAP`
  that they do, and it is read only under that bit. Windows keeps processor 0's in the registry. Darwin gives neither.
- **Caches** come from CPUID leaf 4, or AMD's leaf of the same form where the processor says it has it; from Darwin's
  sysctls for the fastest cores; from Windows' records of processor 0; from sysfs on Linux elsewhere, which is why
  `caches` takes an `Io`. A size is worked out with checked arithmetic, and a cache whose words make no sense is left
  out. FreeBSD and OpenBSD tell a program nothing of them on AArch64.
- Nothing is kept: a program asks once and keeps what it chose. On a processor with cores of several kinds there is no
  one answer, and which core's it is stands at each function.

## Rules

- A feature a user needs that is not listed is added here, never detected by the user: the enum case, its row in
  `src/table.zig`, its row in the README's table and in the tests' tables, which are written from the manual and not
  from the first.
- What a system cannot answer is no. A wrong yes is an illegal instruction in somebody's program.
- Kernels stay with their users, each a module built with the feature enabled, since Zig sets CPU features per
  module. Code outside such a module is never compiled with a feature the CPU may lack.
- A model never says that a kernel runs. `processor` chooses between kernels `has` has said yes to.
- Stability (README): a listed feature keeps its name and meaning, and its answer only grows; an addition is a minor
  version, so users do not switch over `Feature` exhaustively.

## Validation

- The detected set holds the guaranteed one, is stable across calls, and agrees with `has` for every feature; a
  feature not available on the target is never had; each feature belongs to one architecture.
- On Apple silicon, every listed AArch64 feature is reported (Darwin's sysctl says so).
- On AArch64 Linux, the `AT_HWCAP` and `AT_HWCAP2` words ladar reads are those `/proc/self/auxv` shows and every feature
  they name is reported, in a build that links libc and in one that does not. On any other Linux, where ladar does not
  use the word and glibc may give one of its own, it is not zero where the kernel's is not.
- On Windows, every processor feature is reported as kernel32's `IsProcessorFeaturePresent` reports it, those numbered
  64 and above included.
- Every system's decoding agrees with the tests' own tables, on every machine: with every bit set every feature is had;
  with one bit clear, all but that feature and what needs it; with a feature's own bits and those of what it needs,
  that feature. CPUID is answered by a made processor that stops the test at a leaf or an XGETBV a real one must not be
  asked for. Each state of XCR0 is tried.
- On 5,000 seeded cases of CPUID's and `AT_HWCAP`'s words, every feature agrees with those tables and every x86-64 and
  AArch64 one is had at least once.
- What each feature needs holds all that the compiler's own table implies, and each level all of the compiler's level.
- Each feature turned off is off with all that needs it, and no other changes; restoring gives back the first set. A
  token made by hand turns nothing on, and one restored out of order leaves off what needs a feature still off.
- The processor's numbers, its name and its caches are read from words worked out from the manuals, with kinds the
  manuals reserve, a size past 64 bits, a list without end and texts that are no text; and any words give an answer.
  sysfs's lines are read as the kernel writes them, and anything else says nothing.
- The properties are fuzz targets under `bay test --fuzz`, which CI runs every night, as it runs the tests under
  ThreadSanitizer for the detection cell.
- CI runs the tests on x86-64 Linux and Windows and AArch64 Darwin on every landing, and on AArch64 Linux and Windows,
  x86-64 FreeBSD and riscv64 Linux every night. x86-64 Darwin is compiled and linked, and every other target
  compiled.
