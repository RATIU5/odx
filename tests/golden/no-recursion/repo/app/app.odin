package app

import "core:strings"

countdown :: proc(n: int) -> int {
    if n == 0 {
        return 0
    }
    return countdown(n - 1)
}

ping :: proc(n: int) -> int {
    if n == 0 {
        return 0
    }
    return pong(n - 1)
}

first :: proc(n: int) -> int {
    return second(n) + 1
}

second :: proc(n: int) -> int {
    return third(n) + 1
}

third :: proc(n: int) -> int {
    if n == 0 {
        return 0
    }
    return first(n - 1) + 1
}

walk :: proc(n: int) {
    visit := proc(m: int) {
        walk(m - 1)
    }
    visit(n)
}

run :: proc(step: proc(), n: int) {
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

sum :: proc(xs: []int) -> int {
    return sum_of(xs, 0)
}

sum_of :: proc(xs: []int, acc: int) -> int {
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

show_int :: proc(n: int) -> int {
    return n
}

show_string :: proc(s: string) -> int {
    return show(len(s))
}

chain_a :: proc() -> int {
    return chain_b() + 1
}

chain_b :: proc() -> int {
    return chain_c() + 1
}

chain_c :: proc() -> int {
    return 0
}
