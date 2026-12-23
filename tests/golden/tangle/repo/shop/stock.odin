package shop

Depot :: struct {
    shelf: ^Shelf,
}

Shelf :: struct {
    item: ^Item,
}

Item :: struct {
    ledger: ^Ledger,
}

Ledger :: struct {
    posted: i64,
}

post :: proc(l: ^Ledger, o: ^Order) {
    l.posted += 1
}
