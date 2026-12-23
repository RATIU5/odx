package bank

// odx:ignore field-leak the ledger posts both fields itself
Account :: struct {
    balance: i64,
    history: [dynamic]i64,
    id:      i64,
}

label :: proc(a: ^Account) -> i64 {
    return a.id
}

deposit :: proc(amount: i64, a: ^Account) {
    a.balance += amount
    _ = append(&a.history, amount)
}
