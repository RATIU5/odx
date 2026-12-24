#+private file
package app

loop_a :: proc(n: i64) -> i64 {
    if n == 0 {
        return 0
    }
    return turn(n - 1) + 1
}

turn :: proc(n: i64) -> i64 {
    return loop_a(n) + 1
}

reach_turn :: proc(n: i64) -> i64 {
    return turn(n) + 1
}
