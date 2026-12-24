package tool

Ring :: struct($T: typeid) {
    head: i32,
    data: [4]T,
}

ring_push :: proc(r: ^Ring($T), v: T) {
    r.data[r.head] = v
    r.head += 1
}

smash :: proc(n: i32, r: ^Ring(i32)) {
    r.head = n
}

fill :: proc(n: i32, r: ^Ring(i32)) {
    ring_push(r, n + 1)
}
