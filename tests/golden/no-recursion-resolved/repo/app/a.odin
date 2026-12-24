package app

@(private = "file")
step :: proc(n: i64) -> i64 {
    return enter(n) + 1
}

@(private = "file")
loop_a :: proc(n: i64) -> i64 {
    return n + 1
}

start :: proc(n: i64) -> i64 {
    return step(n) + loop_a(n)
}
