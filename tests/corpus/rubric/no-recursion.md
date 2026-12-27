rule:       no-recursion
ignorable:  yes
why:        Recursion has no static bound on stack use or run time.
fix:        Use a loop with an explicit stack; an ignore with a reason is the exception.
