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

## Precision record

`ledger.tsv` holds one verdict per row, tab-separated: rule, project, role, finding key, verdict,
reviewer, compiler, odx release and date. A key is the rule, the relative path, the first 60
characters of the message and an ordinal for equal messages, so a row survives a line moving. A
row whose finding is gone from the run stays in the file and drops out of the count.

- `mise run corpus` first, so `$ODX_CORPUS_DIR/new/<name>.full.jsonl` holds every finding. The
  ledger reads those, never a `counts` snapshot.
- `mise run corpus-sample -- <role> <rule|-> <limit> <seed>` prints a seeded draw of up to `limit`
  findings per rule per project, minus findings already in the ledger. The defaults are `held-out`,
  every rule, 30 and `odx-corpus-1`.
- `mise run corpus-precision` prints each rule's held-out counts, its real share, the 95 percent
  Clopper-Pearson lower bound and a status. The bound is printed and does not gate.
- `tests/corpus/rubric.sh` copies `odx explain <rule>` into `rubric/<rule>.md`. `mise run corpus`
  fails when one differs. The compiler rule `odin` has no rubric.

A rule meets the bar with 30 held-out verdicts and a real share of at least 80 percent. A rule
with fewer than 30 held-out findings prints `thin`, and a rule with none prints `no hits`.

### Verdicts

- `real`: the code breaks the standard in the rule's `odx explain` text. The code being correct, or
  having no bug, doesn't make a finding false.
- `false`: the standard doesn't apply to this code.
- `unsure`: the reviewer can't tell from the code. It counts as false.

### Reviewers

Two reviewers read each finding and its source file with the rule's rubric. They don't see each
other's verdict or the rule's precision so far. A third reviewer settles a disagreement. The
operator audits a seeded 10 percent sample of verdicts, at least 20. A disagreement between the
operator and the reviewers on more than 10 percent of the audit reopens that rule's rows.

Rows for a `tuning` project may be written, and they are not counted. A project's role is checked
against the manifest when the ledger is read, so a row with the wrong role stops the run.
