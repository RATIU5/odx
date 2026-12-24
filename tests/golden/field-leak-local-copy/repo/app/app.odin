package app

import "../bank"

of_call :: proc() -> i32 {
    o := bank.defaults()
    o.called = 1
    return bank.total(&o)
}

of_second_result :: proc() -> i32 {
    _, o := bank.parse(3)
    o.second = 1
    return bank.total(&o)
}

of_copy :: proc(p: ^bank.Options) -> i32 {
    o := p^
    o.copied = 1
    return bank.total(&o)
}

of_choice :: proc(p: bank.Options, first: bool) -> i32 {
    o := p if first else bank.defaults()
    o.chosen = 1
    return bank.total(&o)
}

of_pointer :: proc(p: ^bank.Options) {
    o := bank.live(p)
    o.shared = 1
}

of_range :: proc(list: []bank.Options) {
    for &o in list {
        o.ranged = 1
    }
}

of_slice :: proc(p: ^bank.Options) {
    o := bank.listed(p)
    o[0].listed = 1
}
