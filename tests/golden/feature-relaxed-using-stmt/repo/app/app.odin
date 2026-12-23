#+feature using-stmt
package app

Point :: struct {
    x, y: i64,
}

sum :: proc(using p: ^Point) -> i64 {
    return x + y
}
