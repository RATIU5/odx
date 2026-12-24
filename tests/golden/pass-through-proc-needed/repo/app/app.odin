package app

import "base:builtin"

import "../other"

Visitor :: struct {
    visit: proc(node: i32),
}

Celsius :: distinct i32

Vec :: [3]f32

trace :: proc(node: i32, loud: bool = false) {
    assert(node >= 0)
    assert(!loud)
}

trace_node :: proc(node: i32) {
    trace(node)
}

visitor :: proc() -> Visitor {
    return {visit = trace_node}
}

foreign_visitor :: proc() -> Visitor {
    return {visit = other.shout}
}

to_celsius :: proc(x: i32) -> Celsius {
    return Celsius(x)
}

to_unit :: proc(x: i32) -> other.Unit {
    return other.Unit(x)
}

splat :: proc(x: f32) -> Vec {
    return Vec(x)
}

to_small :: proc(x: i32) -> u8 {
    return builtin.u8(x)
}

forward :: proc(node: i32) {
    trace(node)
}

run :: proc() {
    forward(1)
}
