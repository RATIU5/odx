rule:       partial-switch
ignorable:  yes
why:        `#partial` on a switch over your own enum or union silences the compiler's missing case error, so a variant added later is dropped with no error.
fix:        Add a `case:` that says what happens to the rest, or list every variant and drop `#partial`; an ignore with a reason is the exception.
