package ui

current: i32

through_sibling :: proc() -> bool {
    return active()
}

pressed_none :: proc() -> bool {
    return current > 0
}

pressed_id :: proc(id: i32) -> bool {
    return current == id
}

pressed :: proc {
    pressed_none,
    pressed_id,
}

through_group :: proc() -> bool {
    return pressed()
}

through_chain :: proc() -> bool {
    return through_sibling()
}

check :: proc(x: i32) -> bool {
    if x > 0 {
        return true
    }
    return false
}

through_failing :: proc() -> bool {
    return check(1)
}

accept :: proc(n: ^i32) -> bool {
    if n^ < 0 {
        return false
    }
    n^ += 1
    return true
}
