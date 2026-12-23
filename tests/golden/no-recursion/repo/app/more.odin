package app

pong :: proc(n: int) -> int {
    if n == 0 {
        return 0
    }
    return ping(n - 1)
}
