package app

Bare :: struct #packed {
    kind:  u8,
    value: u32,
}

Pinned :: struct #packed {
    kind:  u8,
    value: u32,
}
#assert(size_of(Pinned) == 5)

Pinned_Elsewhere :: struct #packed {
    kind:  u8,
    value: u32,
}

Wrong_Type :: struct #packed {
    kind:  u8,
    value: u32,
}

Plain :: struct {
    kind:  u8,
    value: u32,
}

Compound :: struct #packed {
    a: u32,
    b: u32,
}
