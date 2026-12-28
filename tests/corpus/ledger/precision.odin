package ledger

import "base:runtime"
import "core:fmt"
import "core:math"
import "core:slice"
import "core:strings"

BAR_VERDICTS :: 30
BAR_PERCENT :: 80.0
BOUND_TAIL :: 0.025
BOUND_STEPS :: 60

#assert(BAR_VERDICTS > 0)
#assert(BAR_PERCENT > 0)
#assert(BAR_PERCENT <= 100)
#assert(BOUND_TAIL > 0)
#assert(BOUND_TAIL < 0.5)
#assert(BOUND_STEPS > 0)

Tally :: struct {
    hits:   i64,
    real:   i64,
    no:     i64,
    unsure: i64,
}

@(require_results)
strings_join :: proc(project, key: string) -> string {
    return fmt.tprintf("%s\x00%s", project, key)
}

@(require_results)
lower_bound :: proc(real, total: i64) -> f64 {
    assert(real >= 0)
    assert(real <= total)
    if real == 0 {
        return 0
    }
    low, high := 0.0, 1.0
    for _ in 0 ..< BOUND_STEPS {
        middle := (low + high) / 2
        if upper_tail(middle, real, total) < BOUND_TAIL {
            low = middle
        } else {
            high = middle
        }
    }
    return (low + high) / 2
}

@(private = "file", require_results)
upper_tail :: proc(p: f64, k, n: i64) -> f64 {
    assert(p > 0)
    assert(p < 1)
    log_p, log_q := math.ln(p), math.ln(1 - p)
    log_choose, sum := 0.0, 0.0
    for i in 0 ..= n {
        if i >= k {
            sum += math.exp(log_choose + f64(i) * log_p + f64(n - i) * log_q)
        }
        if i < n {
            log_choose += math.ln(f64(n - i)) - math.ln(f64(i + 1))
        }
    }
    return sum
}

@(require_results)
precision_table :: proc(
    findings: []Finding,
    rows: []Row,
    rules: []string,
    allocator: runtime.Allocator,
) -> string {
    tallies := make(map[string]Tally, context.temp_allocator)
    present := make(map[string]bool, context.temp_allocator)
    for finding in findings {
        present[strings_join(finding.project, finding.key)] = true
        if finding.role == ROLE_HELD_OUT {
            tally := tallies[finding.rule]
            tally.hits += 1
            tallies[finding.rule] = tally
        }
    }
    for row in rows {
        if row.role == ROLE_HELD_OUT && strings_join(row.project, row.key) in present {
            tallies[row.rule] = add_verdict(tallies[row.rule], row.verdict)
        }
    }
    assert(len(tallies) <= len(findings))
    ordered := slice.clone(rules, context.temp_allocator)
    slice.sort(ordered)
    out := strings.builder_make(allocator)
    fmt.sbprintf(
        &out,
        "%-26s %5s %5s %5s %6s %5s %8s %8s  %s\n",
        "rule",
        "hits",
        "real",
        "false",
        "unsure",
        "n",
        "real%",
        "low95%",
        "bar: 30 verdicts, 80%",
    )
    for rule in ordered {
        write_rule(&out, rule, tallies[rule])
    }
    return strings.to_string(out)
}

@(private = "file", require_results)
add_verdict :: proc(tally: Tally, verdict: string) -> Tally {
    result := tally
    switch verdict {
    case "real":
        result.real += 1
    case "false":
        result.no += 1
    case "unsure":
        result.unsure += 1
    }
    return result
}

@(private = "file")
write_rule :: proc(out: ^strings.Builder, rule: string, tally: Tally) {
    total := tally.real + tally.no + tally.unsure
    percent, bound := "-", "-"
    if total > 0 {
        percent = fmt.tprintf("%.1f%%", f64(tally.real) / f64(total) * 100)
        bound = fmt.tprintf("%.1f%%", lower_bound(tally.real, total) * 100)
    }
    fmt.sbprintf(
        out,
        "%-26s %5d %5d %5d %6d %5d %8s %8s  %s\n",
        rule,
        tally.hits,
        tally.real,
        tally.no,
        tally.unsure,
        total,
        percent,
        bound,
        status_of(tally, total),
    )
}

@(private = "file", require_results)
status_of :: proc(tally: Tally, total: i64) -> string {
    if tally.hits == 0 {
        return "no hits"
    }
    if tally.hits < BAR_VERDICTS {
        return fmt.tprintf("thin (%d hits)", tally.hits)
    }
    if total < BAR_VERDICTS {
        return fmt.tprintf("needs %d more", BAR_VERDICTS - total)
    }
    return "meets" if f64(tally.real) / f64(total) * 100 >= BAR_PERCENT else "below"
}
