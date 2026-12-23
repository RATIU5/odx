package bank

Account :: struct {
    balance: int,
    history: [dynamic]int,
    owner:   string,
    id:      int,
}

Teller :: struct {
    accounts: []Account,
}

Settings :: struct {
    name:  string,
    limit: int,
}

open :: proc(id: int) -> (a: Account) {
    a.id = id
    return
}

label :: proc(a: ^Account) -> int {
    return a.id
}

settle :: proc(t: ^Teller) {
    t.accounts[0].owner = ""
}

deposit :: proc(amount: int, a: ^Account) {
    a.balance += amount
    append(&a.history, amount)
}

limit_of :: proc(s: Settings) -> int {
    return s.limit
}
