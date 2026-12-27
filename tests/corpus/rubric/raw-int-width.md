rule:       raw-int-width
ignorable:  yes
why:        The width of int, uint and uintptr changes with the target, so a value that fits on one build can overflow on another.
fix:        Write a type with an explicit width, such as i64 or u32; an ignore with a reason is the exception.
