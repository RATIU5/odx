package app

start :: proc(n: i32) -> i32 {
    return poll(n) + 1
}

finish :: proc(n: i32) -> i32 {
    when ODIN_OS == .Linux {
        return start(n - 1)
    } else {
        return n
    }
}
