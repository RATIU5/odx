package app

f :: proc(y: i64) -> i32 {
    // odx:ignore auto-cast the callee's type is generated
    x: i32 = auto_cast y
    z: i32 = auto_cast y
    return x + z
}
