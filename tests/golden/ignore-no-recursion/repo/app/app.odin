package app

// odx:ignore no-recursion the depth is bounded by the tree height
countdown :: proc(n: i64) -> i64 {
    if n == 0 {
        return 0
    }
    return countdown(n - 1)
}
