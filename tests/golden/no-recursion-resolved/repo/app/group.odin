package app

fact :: proc {
    fact_i32,
    fact_f32,
}

fact_i32 :: proc(n: i32) -> i32 {
    if n == 0 {
        return 1
    }
    return n * fact(n - 1)
}

fact_f32 :: proc(n: f32) -> f32 {
    return fact_one(n) + 1
}

fact_one :: proc(n: f32) -> f32 {
    return n + 1
}

aliased :: proc(n: i64) {
    if n > 0 {
        other(n - 1)
    }
}

other :: aliased

dispatch :: proc(v: $T) {
    fact_any(v)
}

fact_any :: proc {
    any_i32,
    any_f64,
}

any_i32 :: proc(v: i32) {
    if v > 0 {
        dispatch(v - 1)
    }
}

any_f64 :: proc(v: f64) {
    dispatch_done(v)
}

dispatch_done :: proc(v: f64) {
    assert(v >= 0)
}

use_dispatch :: proc() {
    dispatch(i32(1))
    dispatch(f64(1))
}
