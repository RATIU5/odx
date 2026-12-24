package dep

import "base:intrinsics"

hits: u32

nil_deref :: proc() {
    p: ^u32
    p^ = 1
}

uninitialized :: proc() -> u32 {
    x: u32 = ---
    y := x
    return y
}

plain_read :: proc() -> u32 {
    _ = intrinsics.atomic_add(&hits, 1)
    return hits
}
