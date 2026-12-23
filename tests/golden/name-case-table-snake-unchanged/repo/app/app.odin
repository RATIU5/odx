package app

lookup := [?]i64{1, 2}

Pair :: struct {
    a, b: i64,
}

origin := Pair{0, 0}

first :: proc() -> i64 {
    return lookup[0] + origin.a
}

bump :: proc() {
    lookup[0] += 1
    origin.a = 2
}
