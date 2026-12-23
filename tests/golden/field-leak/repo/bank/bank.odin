package bank

Account :: struct {
    balance: i64,
    history: [dynamic]i64,
    owner:   string,
    id:      i64,
}

Teller :: struct {
    accounts: []Account,
}

Settings :: struct {
    name:  string,
    limit: i64,
}

open :: proc(id: i64) -> (a: Account) {
    a.id = id
    return
}

label :: proc(a: ^Account) -> i64 {
    return a.id
}

settle :: proc(t: ^Teller) {
    t.accounts[0].owner = ""
}

deposit :: proc(amount: i64, a: ^Account) {
    a.balance += amount
    append(&a.history, amount)
}

limit_of :: proc(s: Settings) -> i64 {
    return s.limit
}
