package app

Handle :: struct {
    close: proc(h: ^Handle),
}

close :: proc(h: ^Handle) {
    close := h.close
    close(h)
}

flush :: proc(h: ^Handle) {
    drain := h.close
    drain(h)
}

drain :: proc(h: ^Handle) {
    if h != nil {
        flush(h)
    }
}

spin :: proc(h: ^Handle) {
    h.close(h)
    spin(h)
}
