# odx

> [!WARNING]
> This project is written with AI (Claude), as a proof of concept. I built it to see whether it is any use to me. Use it at your own risk.

## What it is

A strict, opinionated checker for Odin projects. `odx check` runs the compiler with pinned strict flags, then applies rules for format, naming, syntax, asserts, errors and design. It prints one finding per line and exits 0 for none, 1 for findings and 2 for an error. `odx test` and `odx run` also report leaks and bad frees from your tests and your program.

## Why

I want one standard for Odin code that a team can't argue its way out of: no rule settings, no severities, no plugins. The compiler and the printer are pinned, so the same code gives the same result on every machine. Terms are in [GLOSSARY.md](docs/GLOSSARY.md), the principles in [docs/adr/0004-principles.md](docs/adr/0004-principles.md).

## Get started

odx installs through [mise](https://mise.jdx.dev), beside the compiler a project pins. A release carries `odx` and `odinfmt` for macOS on arm64 and for Linux on amd64. The Linux build needs glibc 2.34 or newer, so it runs on Ubuntu 22.04 and later. On any other platform, build odx from source (see Develop). Add both lines to the project's `mise.toml`:

```toml
[tools]
odin = "dev-2026-12"
"github:RATIU5/odx" = "0.6.0"
```

If the repository is private, mise needs a GitHub token that can read it, set as `MISE_GITHUB_TOKEN`.

Then, in your repo:

```sh
mise install
odx init     # writes odx.json and odinfmt.json, and lists failing packages as pending
odx check
odx test     # runs the tests under a memory tracker
odx run      # runs the program under a memory tracker
```

In CI, run `mise run check`, `odx check` and `odx test` as separate steps. `odx test` runs without `-sanitize:address` when the sanitizer can't link or run on the host, and says so in a note on stderr with exit code 0. Set `"require_sanitizer": true` in `odx.json` to make that an error: `odx test` then exits 2 with the code `sanitizer-skipped`. ASan does not see reuse of the temp allocator in this compiler, because the `address_poison` calls in its arena are commented out, so it won't catch temp-arena bugs either way.

Commit `odx.json` and `odinfmt.json`. Format code with an `odinfmt` built from OLS commit `dd0f85d31c91e9d04202cc422288d15b52206474`, which reads the `odinfmt.json`:

```sh
git clone https://github.com/DanielGavin/ols
cd ols
git checkout dd0f85d31c91e9d04202cc422288d15b52206474
./odinfmt.sh   # builds ./odinfmt with the odin on PATH, which must be the pinned compiler
```

In a terminal, `odx check`, `odx test` and `odx run` color their text output: locations in bold, rule IDs in yellow, the summary green or red, and notes dim. The words are the same with or without color. Piped output, `--json` and `--sarif` are never colored. Set `NO_COLOR=1` to turn color off.

Useful commands: `odx --help`, `odx rules`, `odx explain <rule>`. The rest of the behavior, such as `odx.json`, ignores and output, is in [docs/reference.md](docs/reference.md). Release notes are in [CHANGELOG.md](CHANGELOG.md).

## Develop

```sh
mise install
mise run build     # build/odx, the debug build the tests use
mise run fmt       # format odx's sources with the vendored printer
mise run test
mise run golden    # the cases in tests/golden against build/odx
mise run self      # odx check on odx's own sources
mise run release   # build/release/odx
```

`mise tasks` lists the rest, such as `selection`, `e2e` and `dist`. CI runs the build, test, golden and self tasks on macOS and on Linux on every pull request. A release is built by the manual release workflow on both platforms, which creates a draft release `v<release>` that holds both tarballs. Raise `RELEASE` in `odx/rules.odin` first.
