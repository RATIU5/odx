package app

g :: proc(ok: bool) -> bool {
    return ok
}

f :: proc(a, b, c, d, e: bool, n: i64) -> bool {
    if a && b && c && d && e {
        return true
    }
    if (a || b) && (c || d) && e {
        return true
    }
    _ = !a && !b && !c && !d && !e
    _ = a && b && c && d
    _ = a || b || c || d
    _ = g(a && b && c && d) && g(a || b || c || d) && g(a && b)
    _ = n > 1 && n < 9 && n != 5
    _ = n != 6 && n != 7
    return a || b && c || d && e
}
