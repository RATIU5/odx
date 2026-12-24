package app

Io_Error :: enum {
    None,
    Bad,
}

Writer :: proc(n: i64) -> Io_Error

Sink :: struct {
    write: proc(n: i64) -> Io_Error,
    named: Writer,
    quiet: proc(n: i64) -> i64,
}

write :: proc(n: i64) -> Io_Error {
    return nil
}

global := write

drops :: proc(sink: Sink, param: Writer) {
    sink.write(1)
    sink.named(2)
    local := write
    local(3)
    param(4)
    global(5)
    defer sink.write(6)
    defer {
        local(7)
    }
}

handles :: proc(sink: Sink, quiet: proc()) {
    sink.quiet(1)
    quiet()
    Writer(write)
    _ = sink.write(2)
    err := sink.named(3)
    _ = err
}
