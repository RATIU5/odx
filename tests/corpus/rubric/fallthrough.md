rule:       fallthrough
ignorable:  yes
why:        Each switch case stands alone, so no case's code runs on into the next one.
fix:        Share code via one case list or a procedure; an ignore with a reason is the exception.
