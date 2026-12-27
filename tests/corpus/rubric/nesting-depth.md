rule:       nesting-depth
ignorable:  yes
why:        Blocks nested more than 6 deep are hard to follow.
fix:        Return early or extract a procedure; an ignore with a reason is the exception.
