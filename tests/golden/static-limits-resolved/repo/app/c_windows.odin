package app

@(private = "file")
SLOT_CAP :: 16

windows_over :: proc(count: u32) -> bool {
    return true if count > SLOT_CAP else false
}
