package spare

f :: proc(value: f32) -> f32 {
    unused := 1
    // odx:ignore transmute nothing here needs it
    return value
}
