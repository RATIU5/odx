package app

import "../log"

LIMIT :: 4
WIDTH :: 9

Queue :: struct {
    items: [LIMIT]int,
    count: i32,
}

pop_one :: proc(q: ^Queue) -> bool {
    q.count -= 1
    return q.count > 0
}

sum_declared_elsewhere :: proc(q: ^Queue, i: i32) -> int {
    assert(pop_one(q) && i > LIMIT)
    return q.items[i] + q.items[i + 1] + q.items[i + 2]
}

sum_imported :: proc(q: ^Queue, i: i32) -> int {
    log.assert(pop_one(q) && i > LIMIT)
    return q.items[i] + q.items[i + 1] + q.items[i + 2]
}

sum_local :: proc(q: ^Queue, i: i32) -> int {
    if i > WIDTH {
        return 0
    }
    ensure :: proc(ok: bool) {
        _ = ok
    }
    ensure(i < WIDTH)
    if i > 0 {
        ensure(pop_one(q) && i > LIMIT)
    }
    return q.items[i] + q.items[i + 1] + q.items[i + 2]
}

sum_real :: proc(q: ^Queue, i: i32) -> int {
    #assert(LIMIT > 0 && LIMIT < 8)
    ensure(q.count > 0 && i >= 0)
    return q.items[i] + q.items[i + 1] + q.items[i + 2]
}

#assert(size_of(Queue) > 0 && LIMIT > 1)

own_alias :: assert
imported_alias :: log.assert
