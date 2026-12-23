package app

f :: proc() {
    // odx:ignore memory-leak,bad-free odx test judges these
    _ = 1
    // odx:ignore test-failed,test-timeout,address-sanitizer odx test judges these
    _ = 2
    // odx:ignore memory-leak,transmute odx test judges the first
    _ = 3
    // odx:ignore all stale
    _ = 4
}
