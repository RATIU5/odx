package app

foreign import lib "system:c"

foreign lib {
    odx_one :: proc "c" (x: i32) ---
}

data: []u8

Length :: type_of(len(data))

keep :: proc(n: i32) -> Length {
    return Length(n)
}

main :: proc() {
    odx_one(0)
    _ = keep(0)
}
