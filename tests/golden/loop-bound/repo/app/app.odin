package app

f :: proc(cond: bool, n: i64, xs: []i64) {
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
    for i := i64(0); i < n; i += 1 {
    }
    for _ in xs {
    }
    for _ in 0 ..< n {
    }
    rounds := i64(0)
    for {
        rounds += 1
        if rounds > 32 {
            return
        }
    }
}
