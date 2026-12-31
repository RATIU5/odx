# Changelog

All notable changes to odx are listed here, newest first. The format follows [Keep a Changelog](https://keepachangelog.com). A release supports one rule set and one or more compilers, and `odx --version` prints all three.

| Release    | Rule set | Compiler                                               |
| ---------- | -------- | ------------------------------------------------------ |
| 0.8.0-rc.1 | 1        | `dev-2026-12:f2facfbc6`, `dev-2026-12-nightly:0cb00f8` |
| 0.7.0      | 1        | `dev-2026-12-nightly:709b1cf`                          |
| 0.6.0      | 4        | `dev-2026-12-nightly:709b1cf`                          |
| 0.5.0      | 3        | `dev-2026-12-nightly:709b1cf`                          |
| 0.4.0      | 2        | `dev-2026-10-nightly:84bc3fc`                          |
| 0.3.0      | 2        | `dev-2026-10-nightly:84bc3fc`                          |
| 0.2.0      | 2        | `dev-2026-10-nightly:84bc3fc`                          |
| 0.1.0   | 1        | `dev-2026-09-nightly:a2fb372` |

A project on `dev-2026-09` stays on odx 0.1.0.

## 0.8.0-rc.1

A pre-release. It moves odx to newer compilers and keeps rule set 1. Set `"odin"` in `odx.json` to the text `odin version` prints, and change the `odin` entry in `mise.toml` to `dev-2026-12a`.

### Changed

- odx supports two compilers: `dev-2026-12-nightly:0cb00f8`, the dev-2026-12a release, and `dev-2026-12:f2facfbc6`, Odin master at commit f2facfb built from source. A project pinned on `dev-2026-12-nightly:709b1cf` stays on odx 0.7.0.
- `odx --version` and the `compiler-unsupported` error list both compilers.
- `format` uses the printer from OLS commit 15b4ebd, which reads the `core:odin` syntax tree of these compilers. A file can print differently from 0.7.0.
- The compilers' parser now accepts every syntax that odx's parser did, so `parse-unsupported` appears only beside the compiler's own syntax error. The compilers also reject a `do` proc body.

## 0.7.0

Your findings changed. Until 1.0.0 the rule set number stays at 1, so findings can change between 0.x releases without a new number. Set `"version": 1` in `odx.json` in the same commit as the `mise.toml` change, and set `"github:RATIU5/odx"` to `0.7.0`. This resets the rule set number from the 2 to 4 that releases 0.2.0 to 0.6.0 used. Then fix new findings or list their packages under `pending`.

### Added

- `unused-proc` flags a proc in an imported package that nothing calls, and a proc only tests call.
- `partial-switch` flags a `#partial switch` over an enum or union that your project declares and that has no `case:` default, because a variant added later is dropped with no error. It says how many variants the switch leaves out, or that it handles all of them, in which case `#partial` can go.
- `partial-switch` also checks a switch on an indexed element such as `kinds[0]` or `events[i]`, and tells two types with the same name apart by the cases the switch names, staying quiet when the cases fit both.
- `temp-escape` flags memory from the temp allocator that a stored parameter or a store keeps past the next `free_all`. A struct field named `temp_allocator` is not read as the temp allocator, and a store through a pointer parameter (`out^ = ...`) is not a keep.
- `odx check --json` findings carry a `fix` key with the same fix text as `odx explain <rule>`.
- `odx.json` field `require_sanitizer`. When it is true and AddressSanitizer can't run on the host, `odx test` exits 2 with the error code `sanitizer-skipped` instead of a note.
- The text output is colored on a terminal. `NO_COLOR` and `TERM=dumb` turn it off, and JSON and SARIF are never colored.

### Performance

- Semantic rules share parsed files across packages and index declarations once per file, which cut a check of a large project by about 10 percent with the same findings and the same peak memory. The parsed-file cache is capped at 256 MiB.

### Fixed

- An `odx.json` nested more than 128 levels deep now reports `config-invalid` instead of ending odx with a crash.
- A file with more than 1000 levels of nested brackets now reports `parse-unsupported` instead of ending odx with a crash and no findings.
- A file with more than 100000 operators in a row, such as a flat `1 + 1 + ...` chain, now reports `parse-unsupported` too.

### Changed

- `resource-defer` sees a local released by a project proc that deletes its pointer parameter, and reports it as freed without `defer` instead of never freed.
- `transmute` no longer reports `transmute([]u8)` or `transmute([]byte)` of a value that is a `string`, which the compiler offers no cast for. Its fix text now names `simd.from_array`.
- `field-leak` no longer reports a write made through a package-level variable of the type's own package, or by an `@(init)` proc, a proc that the package uses as a value, or a proc literal passed as an argument (procs whose signature is forced).
- `loop-bound` accepts a `for {}` whose body adds a nonzero integer to a counter, or subtracts one, and then leaves the loop with `return` or `break` once the counter passes a limit that is a literal or a name. A counter tested with `==` must step by one, a `continue` before the step or a counter declared inside the loop cancels the acceptance.
- `static-limits` counts a constant only when it is an integer that a condition uses as a direct operand of `<`, `<=`, `>`, `>=` or a range, also through parentheses, a cast or conversion, or `min`, `max`, `clamp` and `abs`. Float constants, constants compared with `==` or `!=`, bit flags, constants used in arithmetic, and `len` of a string literal are no longer reported.
- `raw-int-width` flags a type alias of `int`, `uint` or `uintptr`.
- `raw-int-width` no longer flags an `int` cast that fills a fixed-array field of a core, base or vendor struct whose element type is `int`.
- `unchecked-error` flags a call that drops a lone `bool` result, only when the proc can signal failure, so a proc that always returns `true` is not flagged.
- `name-abbreviation` flags `prj`, `edtr` and `asts`.
- `wide-directory` allows 40 files per directory, or 100 with test files.
- `raw-int-width` no longer flags an `int`, `uint` or `uintptr` inside a proc that takes an `Allocator_Mode`, since an allocator proc's signature is fixed by `Allocator_Proc`.
- `name-abbreviation` no longer flags `buf`, `ptr`, `src`, `dst` or `str`, the names the Odin core library uses.
- `name-case` accepts one leading underscore on a name, such as `_init`, `_State` and `_LIMIT`.
- `name-case` skips a file whose leading comments say it is generated and end with `do not edit`, such as `// Machine generated. Do not edit.`, reading past `#+` tags and a block comment.
- `static-limits` counts a constant used in an ordering bound next to an integer literal, such as `i < LIMIT - 1` and `2 * LIMIT <= n`.
- `odx test` reports an error and exits 2 when the sanitizer note cannot be written to stderr, instead of exiting clean with no tests run.
- `package-name` accepts a package named for its directory path joined by underscores, such as `encoding_json` in `encoding/json`.
- `unused-proc` no longer reports a proc as used only by tests when it sits in a package named `*_test`, since the whole package is test code.
- `unchecked-error` follows a proc that returns another proc's result through the files of an imported package, so `button` returning `label` returning `clicked()` is no longer judged unresolved and flagged.
- `unchecked-error` no longer flags a dropped `bool` from a proc named `accept`, ending in `_accept`, or starting with `is_`, `has_`, `can_` or `should_`, since those report state, not failure.

## 0.6.0

Your findings changed. This release runs rule set 4 on the same compiler as 0.5.0. Set `"version": 4` in `odx.json` in the same commit as the `mise.toml` change, and set `"github:RATIU5/odx"` to `0.6.0`. Then fix new findings or list their packages under `pending`.

### Added

- `odx test` runs each package's tests and reports leaks, bad frees, failures and timeouts as findings.
- `odx run` runs a package's `main` under a memory tracker and reports its leaks and bad frees.
- Both use AddressSanitizer when it works on the host.
- Rules for tests and runs: `memory-leak`, `bad-free`, `test-failed`, `test-timeout` and `address-sanitizer`.
- Rules for asserts and errors: `assert-pure`, `assert-on-error`, `assert-density`, `assert-alias`, `unchecked-error`, `unchecked-allocator-error` and `static-limits`.
- Rules for control flow and memory: `no-recursion`, `loop-bound`, `condition-complexity`, `implicit-allocator`, `resource-defer`, `raw-int-width` and `struct-size-assert`.
- Rules for design and names: `pass-through-proc`, `shallow-module`, `field-leak`, `tangle`, `no-using`, `name-qualifier-order` and `name-abbreviation`.
- `// odx:ignore-file <reason>` ignores every ignorable rule in one file.

### Changed

- A procedure body may hold 70 counted lines.
- The compiler also runs with `-vet-atomic-access`, `-vet-nil-deref` and `-vet-uninitialized`.
- Every rule can be ignored with a reason except `odin`, `ignore-invalid`, `ignore-unused` and `pending-stale`.
- `odx.json` may not set a test define that can hide a failure or a leak.

### Fixed

- odx exits 2 when the compiler leaves out data it needs, where some checks passed without it.
- odx accepts an `odin` that sits behind a shim or wrapper script.

## 0.5.0

Your findings changed. This release runs rule set 3 on the `dev-2026-12` compiler. Set `"version": 3` and `"odin": "dev-2026-12-nightly:709b1cf"` in `odx.json` in the same commit as the `mise.toml` change, and set `"github:RATIU5/odx"` to `0.5.0`. odx refuses an `odx.json` with `"version": 2`. Then fix new findings or list their packages under `pending`.

### Added

- `odx check --sarif` prints the findings as SARIF.
- `odx check --summary-line` prints one line with the counts.
- Each finding gets a stable key. It is used inside odx and is not printed.
- Rules `assert-split`, `time-in-test`, `long-file` and `wide-directory`.

### Changed

- Needs the compiler `dev-2026-12-nightly:709b1cf`.
- The `format` rule now expects 4-space indentation.
- `block-comment`, `one-line-block`, `auto-cast` and `import-order` can be ignored with `odx:ignore`.
- `name-case` and `feature-relaxed` can no longer be ignored.

## 0.4.0

Your findings, messages, exit codes and JSON keys are the same as in 0.3.0. Upgrading needs no change to `odx.json`; set `"github:RATIU5/odx"` to `0.4.0` in `mise.toml`. The 0.2.0 and 0.3.0 releases carry no download, so install 0.4.0 or later.

### Added

- The release carries a build of `odx` and `odinfmt` for Linux on amd64 beside the one for macOS on arm64. It needs glibc 2.34 or newer, so it runs on Ubuntu 22.04 and later.
- CI runs every gate on Linux as well as macOS.

## 0.3.0

Your findings, messages, exit codes and existing JSON keys are the same as in 0.2.0. Upgrading needs no change to `odx.json`; set `"github:RATIU5/odx"` to `0.3.0` in `mise.toml`.

### Added

- `odx rules` lists each rule and why it exists. `odx explain <rule>` also says how to fix it. Both take `--json` and need no repo, no `odx.json` and no `odin` on `PATH`.
- `odx check --max-findings N` prints only the first N finding lines and says so on stderr. It can't be combined with `--json`.
- The `--json` summary lists the `targets` odx compiles for.
- `odx --help` lists every error code and says what `odx --version` guarantees.

### Changed

- `odx check` is much faster on repos with many directories and long `exclude_dirs`, `vendored` or `pending` lists. A test repo with 4000 directories and 3000 listed ones went from 4.4 s to 0.2 s.
- The README is shorter. The rest of the behavior is in `docs/reference.md`.
- odx asks the compiler for at most 10000 errors per package and target, where it asked for a million. A package with more compile errors than that has the rest left out.

### Fixed

- A file tag such as `#+vet` after the `package` line no longer ends the run with a `compiler-output` timeout. The compiler loops on it for minutes when asked for a million errors.
- A collection path that is a FIFO no longer hangs odx on Linux.

## 0.2.0

Moves to the `dev-2026-10` compiler and rule set 2. The rules are the same 24, but `format` and `parse-unsupported` results come from a printer and a parser built with the new compiler, so some code can get new findings.

### Changed

- Needs the compiler `dev-2026-10-nightly:84bc3fc`.
- Refuses an `odx.json` with `"version": 1`. To upgrade, raise `version` to 2 and `odin` to the new compiler in the same commit as the `mise.toml` change, then fix new findings or list their packages under `pending`.

## 0.1.0

First release, for the compiler `dev-2026-09-nightly:a2fb372`.

### Added

- `odx check` with `--json` and `--pending`, `odx init`, `--help` and `--version`.
- 24 rules for format, naming and syntax, ignores, `pending` packages and `vendored` trees.
- Formatting checked against the vendored OLS printer.
- Every package checked for `darwin_arm64` and `linux_amd64`.
- Release builds for macOS on arm64.
