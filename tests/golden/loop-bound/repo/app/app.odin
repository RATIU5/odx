package app

f :: proc(cond: bool, n: int, xs: []int) {
    for {
        break
    }
    for true {
        break
    }
    outer: for {
        break outer
    }
    g := proc() {
        for {
            break
        }
    }
    g()
    for cond {
        break
    }
    for i := 0; i < n; i += 1 {
    }
    for _ in xs {
    }
    for _ in 0 ..< n {
    }
}
