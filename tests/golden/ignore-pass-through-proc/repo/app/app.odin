package app

add :: proc(a: int, b: int) -> int {
    return a + b
}

// odx:ignore pass-through-proc the name is part of the public interface
plain_forward :: proc(a: int, b: int) {
    add(a, b)
}
