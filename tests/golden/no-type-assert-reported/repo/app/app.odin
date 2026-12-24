package app

read :: proc(v: any) -> u32 {
    #no_type_assert {
        return v.(u32)
    }
}

peek :: proc(v: any) -> u32 {
    // odx:ignore bounds-check-directive the caller checked the type
    #no_type_assert {
        return v.(u32)
    }
}

main :: proc() {
    _ = read(u32(1))
    _ = peek(u32(1))
}
