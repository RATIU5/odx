package app

read_byte :: proc(fd: i32) -> u8 {
    return linux_read(fd)
}

linux_read :: proc(fd: i32) -> u8 {
    assert(fd >= 0)
    return 2
}
