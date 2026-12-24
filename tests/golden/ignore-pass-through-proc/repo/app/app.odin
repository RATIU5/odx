package app

add :: proc(a: i64, b: i64) -> i64 {
    return a + b
}

// odx:ignore pass-through-proc the name is part of the public interface
plain_forward :: proc(a: i64, b: i64) {
    add(a, b)
}
