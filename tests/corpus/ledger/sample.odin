package ledger

import "base:runtime"
import "core:slice"

FNV_OFFSET :: u64(14695981039346656037)
FNV_PRIME :: u64(1099511628211)

Scored :: struct {
    finding: Finding,
    score:   u64,
}

@(require_results)
hash_parts :: proc(parts: []string) -> u64 {
    hash := FNV_OFFSET
    for part in parts {
        for i in 0 ..< len(part) {
            hash = (hash ~ u64(part[i])) * FNV_PRIME
        }
        hash = hash * FNV_PRIME
    }
    return hash
}

@(require_results)
draw :: proc(
    findings: []Finding,
    judged: []Row,
    role, rule: string,
    limit: i32,
    seed: string,
    allocator: runtime.Allocator,
) -> []Finding {
    assert(limit >= 0)
    done := make(map[string]bool, context.temp_allocator)
    for row in judged {
        done[judged_id(row.project, row.key)] = true
    }
    scored := make([dynamic]Scored, context.temp_allocator)
    for finding in findings {
        if finding.role != role || (rule != "" && finding.rule != rule) {
            continue
        }
        if judged_id(finding.project, finding.key) in done {
            continue
        }
        score := hash_parts([]string{seed, finding.project, finding.rule, finding.key})
        _, _ = append(&scored, Scored{finding, score})
    }
    slice.sort_by(scored[:], scored_less)
    return take_per_group(scored[:], limit, allocator)
}

@(private = "file", require_results)
judged_id :: proc(project, key: string) -> string {
    return strings_join(project, key)
}

@(private = "file")
scored_less :: proc(a, b: Scored) -> bool {
    if a.finding.project != b.finding.project {
        return a.finding.project < b.finding.project
    }
    if a.finding.rule != b.finding.rule {
        return a.finding.rule < b.finding.rule
    }
    if a.score != b.score {
        return a.score < b.score
    }
    return a.finding.key < b.finding.key
}

@(private = "file", require_results)
take_per_group :: proc(scored: []Scored, limit: i32, allocator: runtime.Allocator) -> []Finding {
    taken := make([dynamic]Finding, allocator)
    in_group: i32
    for item, i in scored {
        first := i == 0 || scored[i - 1].finding.project != item.finding.project
        first ||= scored[i - 1].finding.rule != item.finding.rule
        in_group = 0 if first else in_group
        if in_group < limit {
            _, _ = append(&taken, item.finding)
            in_group += 1
        }
    }
    return taken[:]
}
