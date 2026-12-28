rule:       ignore-invalid
ignorable:  no
why:        An ignore odx can't apply looks like an exception while it suppresses nothing.
fix:        Write // odx:ignore <rules> <reason> above the code, naming only ignorable rules.
