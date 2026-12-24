package bank

Options :: struct {
    called: i32,
    second: i32,
    copied: i32,
    chosen: i32,
    shared: i32,
    ranged: i32,
    listed: i32,
    kept:   i32,
}

defaults :: proc() -> (o: Options) {
    return
}

parse :: proc(n: i32) -> (ok: bool, o: Options) {
    o.called = n
    return true, o
}

live :: proc(o: ^Options) -> ^Options {
    return o
}

listed :: proc(o: ^Options) -> []Options {
    return ([^]Options)(o)[:1]
}

total :: proc(o: ^Options) -> i32 {
    return o.called + o.kept
}
