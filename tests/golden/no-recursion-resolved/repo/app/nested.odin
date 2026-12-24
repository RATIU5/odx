package app

outer :: proc(n: i64) {
    inner :: proc(a: i64) {
        if a > 0 {
            inner(a - 1)
        }
    }
    inner(n)
}

when true {
    in_when :: proc(a: i64) {
        if a > 0 {
            in_when(a - 1)
        }
    }
}

unused_generic :: proc(a: $T) {
    unused_generic(a)
}

other_target :: proc() {
    when ODIN_OS == .Windows {
        other_target()
    }
}
