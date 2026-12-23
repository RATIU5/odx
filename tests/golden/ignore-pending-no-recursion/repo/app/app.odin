package app

countdown :: proc(n: i64) -> i64 {
    if n == 0 {
        return 0
    }
    return countdown(n - 1)
}
