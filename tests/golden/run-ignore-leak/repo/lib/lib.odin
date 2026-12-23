package lib

cached :: proc() -> []int {
    // odx:ignore memory-leak cached for the process lifetime
    return make([]int, 2)
}

uncached :: proc() -> []int {
    return make([]int, 3)
}
