package app

f :: proc(n: int) -> int {
    total := 0
    if n > 1 {
        if n > 2 {
            if n > 3 {
                if n > 4 {
                    if n > 5 {
                        if n > 6 {
                            defer {
                                total += 1
                            }
                            total += 2
                        }
                    }
                }
            }
        }
    }
    return total
}
