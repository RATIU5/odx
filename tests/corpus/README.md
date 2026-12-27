# Corpus

Pinned third-party Odin projects that odx is run over, to see what a rule change does outside odx
and plastella. The sources are never copied into this repo. A project is fetched by commit SHA into
`~/.cache/odx-corpus/clones`, copied to `~/.cache/odx-corpus/run`, and run with an `odx.json` the
runner writes. `ODX_CORPUS_DIR` moves that directory. It stays outside the repo, so `mise run self`
does not walk third-party sources.

```
mise run corpus                  # run every project and compare with tests/corpus/snapshots
mise run corpus -- orui ols      # only these projects
mise run corpus -- --update      # rewrite the snapshots, after a rule change on purpose
```

Exit 0 means no drift. Exit 1 means a snapshot differs or is missing, and the output names each
rule whose total moved. Exit 2 means a project could not be fetched or run. The first run needs the
network. It is not part of `golden`, `test` or `self`.

## manifest.tsv

Tab-separated, one project per row.

| Column | Meaning |
| --- | --- |
| name | the directory and snapshot name |
| repo | the clone URL, or `local:<path>` for a project on this machine |
| sha | the commit to fetch, or `-` for a local project |
| license | the project's SPDX license |
| role | `held-out` or `tuning` for the precision record, `own` for odx itself, `private` for a local row |
| kind | `app` or `library` |
| vendored | comma-separated dirs written to `vendored` in the run's `odx.json`, or `-` |
| collections | comma-separated `name=path` entries for `collections`, or `-` |
| defines | comma-separated `NAME=value` entries for `defines`, or `-` |
| snapshot | `full` keeps every finding, `counts` keeps one line per rule and directory |

A `full` snapshot over 200,000 bytes fails the run, so its row has to become `counts`.

`ODX_CORPUS_EXTRA` names a second manifest of the same columns. Use it for a project that stays on
your machine. A `private` row is compared with a snapshot under `$ODX_CORPUS_DIR/local`, not in git.

## Snapshots

The first line is a header with the odx release, the rules number, the compiler pin and the
targets. A `full` snapshot then has one JSON object per finding, sorted by path, line, column, rule
and message. A `counts` snapshot has one line per rule and directory. A path that starts with "/"
is refused, so a snapshot holds nothing of the machine it came from.

A package that does not compile gives only its compiler errors, which are the `odin` rule. Odx hides
that package's other findings.
