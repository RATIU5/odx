package app

f :: proc(a, b, c, d: bool) -> bool {
    // odx:ignore condition-complexity the four flags are one record's validity
    return a && b && c && d
}
