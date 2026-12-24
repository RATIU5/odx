package app

import "base:intrinsics"

import "../third_party/dep"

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

main :: proc() {
    dep.nil_deref()
    nil_deref()
    _ = uninitialized()
    _ = plain_read()
}
