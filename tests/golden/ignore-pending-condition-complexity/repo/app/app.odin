package app

f :: proc(a, b, c, d, e: bool) -> bool {
    // odx:ignore condition-complexity the five flags are one record's validity
    ok := a && b && c && d && e
    return ok && a && b && c && d
}
