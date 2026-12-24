package app

Wire :: struct #packed {
    a: u8,
    b: u32,
}

WIRE_SIZE :: size_of(Wire)
#assert(WIRE_SIZE == 5)

Gated :: struct #packed {
    a: u8,
    b: u32,
}

when size_of(rawptr) == 8 {
    #assert(size_of(Gated) == 5)
}

Loose :: struct #packed {
    a: u8,
    b: u32,
}

LOOSE_ALIGN :: align_of(Loose)
LOOSE_SIZE :: size_of(Loose)
#assert(LOOSE_ALIGN == 1)
