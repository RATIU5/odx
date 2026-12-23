package app

import "../bank"

rename :: proc(s: ^bank.Settings, a: ^bank.Account) {
    s.name = "new"
    s.limit += 1
    a.owner = s.name
}

forget :: proc(n: int, a: ^bank.Account) {
    clear(&a.history)
    a.balance = n
}
