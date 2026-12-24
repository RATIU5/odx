package app

import "core:strings"

countdown :: proc(n: i64) -> i64 {
    if n == 0 {
        return 0
    }
    return countdown(n - 1)
}

ping :: proc(n: i64) -> i64 {
    if n == 0 {
        return 0
    }
    return pong(n - 1)
}

first :: proc(n: i64) -> i64 {
    return second(n) + 1
}

second :: proc(n: i64) -> i64 {
    return third(n) + 1
}

third :: proc(n: i64) -> i64 {
    if n == 0 {
        return 0
    }
    return first(n - 1) + 1
}

walk :: proc(n: i64) {
    visit := proc(m: i64) {
        walk(m - 1)
    }
    visit(n)
}

run :: proc(step: proc(), n: i64) {
    for _ in 0 ..< n {
        step()
    }
}

step :: proc() {
    run(nil, 0)
}

has_prefix :: proc(s: string) -> bool {
    return strings.has_prefix(s, "app")
}

sum :: proc(xs: []i64) -> i64 {
    return sum_of(xs, 0)
}

sum_of :: proc(xs: []i64, acc: i64) -> i64 {
    total := acc
    for x in xs {
        total += x
    }
    return total
}

show :: proc {
    show_int,
    show_string,
}

show_int :: proc(n: i64) -> i64 {
    return n
}

show_string :: proc(s: string) -> i64 {
    return show(i64(len(s)))
}

chain_a :: proc() -> i64 {
    return chain_b() + 1
}

chain_b :: proc() -> i64 {
    return chain_c() + 1
}

chain_c :: proc() -> i64 {
    return 0
}
