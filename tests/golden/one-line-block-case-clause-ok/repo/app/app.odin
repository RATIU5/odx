package app

f :: proc(n: i64) {
    switch n {
    case 1: g(1)
    case: g(0)
    }
}

g :: proc(n: i64) {
    _ = n
}
