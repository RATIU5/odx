package app

area :: proc(r: i64) -> i64 {
    scale :: 3
    SCALE :: 3
    point :: struct {
        x: i64,
    }
    Point :: struct {
        x: i64,
    }
    a := point{r}
    b := Point{r}
    return a.x * scale + b.x * SCALE
}
