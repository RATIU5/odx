rule:       static-limits
ignorable:  yes
why:        A fixed limit that no assert mentions is an unchecked assumption, so changing it can silently break the code that relies on it.
fix:        Name the constant in an `assert` or `#assert` that states what it must satisfy; an ignore with a reason is the exception.
