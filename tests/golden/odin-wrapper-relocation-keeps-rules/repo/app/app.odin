package app

import "../wrap"

Point :: struct {
    x: i64,
}

lowest :: proc() -> Point {
    return wrap.smallest([]Point{})
}
