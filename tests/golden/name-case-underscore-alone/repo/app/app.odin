package app

_ := next()

next :: proc "contextless" () -> i64 {
    return 1
}

pair :: proc() -> (i64, bool) {
    return 1, true
}

count :: proc(items: []i64, _: bool) -> (n: i64) {
    _, ok := pair()
    for _ in items {
        n += 1
    }
    for _, _ in items {
        n += 1
    }
    if !ok {
        n = 0
    }
    return
}
