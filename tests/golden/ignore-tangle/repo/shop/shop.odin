package shop

// odx:ignore tangle one record graph
Address :: struct {
    region: ^Region,
}

Region :: struct {
    depot: ^Depot,
}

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
    order: ^Order,
}

Order :: struct {
    customer: ^Customer,
}

Customer :: struct {
    address: ^Address,
}
