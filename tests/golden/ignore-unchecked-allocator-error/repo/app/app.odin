package app

fill :: proc(list: ^[dynamic]i32) {
    // odx:ignore unchecked-allocator-error the list is reserved by the caller
    append(list, 1)
}

fill_again :: proc(list: ^[dynamic]i32) {
    // odx:ignore unchecked-allocator-error
    append(list, 2)
}
