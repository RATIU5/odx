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
    posted: int,
}

post :: proc(l: ^Ledger, o: ^Order) {
    l.posted += 1
}
