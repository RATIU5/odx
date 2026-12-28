package app

bytes :: proc(s: []u16) -> []u8 {
    // odx:ignore transmute a string viewed as bytes without a copy
    return transmute([]u8)s
}
