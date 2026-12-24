package app

Handler :: proc(Value: i64, index: i64) -> (Ok: bool)

Unnamed :: proc(_: i64, _: string) -> (i64, bool)

scale :: proc(Count: i64, userName := "x", factor: i64 = 2) -> (Total: i64, ok: bool) {
    Total = Count * factor + i64(len(userName))
    ok = true
    return
}

apply :: proc(items: []i64, visit: proc(Item: i64)) {
    for item in items {
        visit(item)
    }
}
