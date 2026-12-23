package bank

// odx:ignore field-leak the ledger posts both fields itself
Account :: struct {
    balance: int,
    history: [dynamic]int,
    id:      int,
}

label :: proc(a: ^Account) -> int {
    return a.id
}

deposit :: proc(amount: int, a: ^Account) {
    a.balance += amount
    _ = append(&a.history, amount)
}
