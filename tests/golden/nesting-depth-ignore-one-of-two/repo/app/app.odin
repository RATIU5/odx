package app

f :: proc(n: i64) -> i64 {
    total: i64
    if n > 1 {
        if n > 2 {
            if n > 3 {
                if n > 4 {
                    if n > 5 {
                        if n > 6 {
                            // odx:ignore nesting-depth the parser's states nest this deep
                            if n > 7 {
                                total += 1
                            }
                            if n > 8 {
                                total += 2
                            }
                        }
                    }
                }
            }
        }
    }
    return total
}
