package app

Pair :: struct {
    a, b: i64,
}

NAMES := [?]string{"a", "b"}

ORDER := []i64{3, 1, 2}

ORIGIN := Pair{0, 0}

first :: proc() -> string {
    return NAMES[0]
}

count :: proc() -> (n: i64) {
    for name in NAMES {
        n += i64(len(name))
    }
    return n + i64(len(NAMES))
}
