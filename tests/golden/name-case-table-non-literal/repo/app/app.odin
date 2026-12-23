package app

Pair :: struct {
    a, b: i64,
}

count: i64

total := 5

started := start()

pair: Pair

COUNT: i64

TOTAL := 5

STARTED := start()

PAIR: Pair

start :: proc "contextless" () -> i64 {
    return 1
}

sum :: proc() -> i64 {
    local := Pair{1, 2}
    LOCAL := Pair{3, 4}
    return local.a + LOCAL.b
}
