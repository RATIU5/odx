package app

Shape :: union {
    i64,
    f32,
}

walk :: proc(items: []i64, shape: Shape) -> (sum: i64) {
    Outer: for Item, Index in items {
        if Item < 0 {
            break Outer
        }
        sum += Item + i64(Index)
    }
    rows: for item, index in items {
        if item < 0 {
            break rows
        }
        sum += item + i64(index)
    }
    copies := [3]i64{1, 2, 3}
    for &Elem in copies {
        Elem += 1
    }
    for I := 0; I < 3; I += 1 {
        sum += copies[I]
    }
    #unroll for Step in 0 ..< 2 {
        sum += i64(Step)
    }
    Pick: switch Value in shape {
    case i64:
        sum += Value
        break Pick
    case f32:
        sum += i64(Value)
    }
    switch value in shape {
    case i64:
        sum += value
    case f32:
        sum += i64(value)
    }
    Scope: {
        if sum > 10 {
            break Scope
        }
        sum = 10
    }
    Check: if sum > 20 {
        if sum > 30 {
            break Check
        }
        sum = 20
    }
    return
}
