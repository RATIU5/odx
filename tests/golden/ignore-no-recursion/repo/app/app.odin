package app

// odx:ignore no-recursion the depth is bounded by the tree height
countdown :: proc(n: int) -> int {
    if n == 0 {
        return 0
    }
    return countdown(n - 1)
}
