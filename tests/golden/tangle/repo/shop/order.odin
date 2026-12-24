package shop

Order :: struct {
    customer: ^Customer,
}

Customer :: struct {
    address: ^Address,
}

Address :: struct {
    region: ^Region,
}

Region :: struct {
    depot: ^Depot,
}
