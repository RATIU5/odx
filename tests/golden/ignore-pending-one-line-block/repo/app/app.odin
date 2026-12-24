package app

f :: proc(ok: bool) -> i64 {
    // odx:ignore one-line-block a guard kept short on purpose
    if ok {return 1}
    if !ok {return 2}
    return 0
}
