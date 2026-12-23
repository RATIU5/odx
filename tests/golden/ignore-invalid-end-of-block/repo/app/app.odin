package app

f :: proc(n: i64) {
    if n > 0 {
        x := "short"
        _ = x
        // odx:ignore line-length meant for the next statement
    }
    y := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    _ = y
}
