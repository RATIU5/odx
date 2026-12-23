package app

add :: proc(a: int, b: int) -> int {
    return a + b
}

// odx:ignore pass-through-proc the name is part of the public interface
does_more :: proc(a: int, b: int) -> int {
    return add(a, b) + 1
}
