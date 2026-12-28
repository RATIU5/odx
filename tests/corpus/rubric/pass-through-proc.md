rule:       pass-through-proc
ignorable:  yes
why:        A proc that only forwards its parameters to another call adds a name and a hop without adding behavior.
fix:        Call the target directly, or give the proc work to do; an ignore with a reason is the exception.
