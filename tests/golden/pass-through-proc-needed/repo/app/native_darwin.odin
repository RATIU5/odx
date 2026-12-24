package app

read_byte :: proc(fd: i32) -> u8 {
    return darwin_read(fd)
}

darwin_read :: proc(fd: i32) -> u8 {
    assert(fd >= 0)
    return 1
}
