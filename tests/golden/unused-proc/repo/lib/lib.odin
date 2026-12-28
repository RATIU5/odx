package lib

used :: proc() {}

dead :: proc() {}

recursive :: proc(n: i32) {
    if n > 0 {
        recursive(n - 1)
    }
}

tested :: proc() {}

gated :: proc() {}

gated_inline :: proc() {}

@(private)
hidden :: proc() {}

@(private)
private_tested :: proc() {}

@(init)
boot :: proc "contextless" () {}
