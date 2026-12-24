package covered

f :: proc(value: f32) -> u32 {
    unused := 1
    // odx:ignore transmute the C header spells it this way
    return transmute(u32)value
}
