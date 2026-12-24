package app

import "core:mem"

main :: proc() {
    bytes, err := mem.alloc_bytes(8, mem.DEFAULT_ALIGNMENT, context.allocator)
    if err != nil {
        return
    }
    defer mem.free(raw_data(bytes), context.allocator)
    defer mem.free_all(context.temp_allocator)
    save()
}

save :: proc() -> Save_Error {
    return nil
}

Save_Error :: enum u8 {
    None,
}
