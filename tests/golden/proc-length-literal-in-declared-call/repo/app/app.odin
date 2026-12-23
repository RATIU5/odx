package app

apply :: proc(a: i64, f: proc(a: i64) -> i64) -> i64 {
    return f(a)
}

g :: proc() -> i64 {
    total := apply(1, proc(a: i64) -> i64 {
        weight: i64
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        weight += 1
        return a + weight
    })
    return total
}
