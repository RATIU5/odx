package lib

@(deprecated = "use greet")
old_greet :: proc() -> i64 {
    return 1
}

greet :: proc() -> i64 {
    spare := 2
    return old_greet()
}
