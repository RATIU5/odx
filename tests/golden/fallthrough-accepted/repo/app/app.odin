package app

// fallthrough in a comment is not a statement.
f :: proc(n: i64) -> i64 {
    total: i64
    switch n {
    case 1, 2:
        total += 1
    }
    return total
}
