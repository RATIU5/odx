package app

import "core:slice"

S :: struct {
    a: i64,
}

lowest :: proc() -> S {
    return slice.min([]S{})
}
