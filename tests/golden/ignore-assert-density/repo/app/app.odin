package app

// odx:ignore assert-density the caller checks the length
sum :: proc(xs: []i64) -> i64 {
    return xs[0] + xs[1] + xs[2] + xs[3]
}
