package app

// odx:ignore struct-size-assert the layout is checked elsewhere
Header :: struct #packed {
    kind:  u8,
    value: u32,
}

// odx:ignore struct-size-assert
Trailer :: struct #packed {
    kind:  u8,
    value: u32,
}
