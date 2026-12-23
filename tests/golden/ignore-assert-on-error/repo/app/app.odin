package app

Error :: enum {
    None,
    Bad,
}

f :: proc(e: Error) {
    // odx:ignore assert-on-error the caller guarantees the error is nil in every build
    assert(e == nil)
}
