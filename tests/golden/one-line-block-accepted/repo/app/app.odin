package app

f :: proc(ok: bool) -> i64 {
    if ok {
        return 1
    }
    for i in 0 ..< 3 {
        g(i64(i))
    }
    return 0
}

g :: proc(n: i64) {
    _ = n
}
