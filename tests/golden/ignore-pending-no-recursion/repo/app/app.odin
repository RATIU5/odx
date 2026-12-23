package app

countdown :: proc(n: int) -> int {
    if n == 0 {
        return 0
    }
    return countdown(n - 1)
}
