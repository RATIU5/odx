package app

f :: proc(ok: bool) -> i64 {
    if ok {return 1}
    for i in 0 ..< 3 {g(i64(i))}
    {g(4)}
    when ODIN_DEBUG {g(5)}
    if !ok {g(6)} else {g(7)}
    return 0
}

g :: proc(n: i64) {
    _ = n
}
