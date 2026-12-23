package app

f :: proc(n: i64) -> i64 {
    total: i64
    switch n {
    case 1:
        total += 1
        // odx:ignore fallthrough case 1 adds to what case 2 adds
        fallthrough
    case 2:
        total += 2
    }
    return total
}
