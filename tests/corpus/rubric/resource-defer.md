rule:       resource-defer
ignorable:  yes
why:        A local that owns an allocation and never frees it leaks on every path out of the proc.
fix:        Free it with a defer next to the allocation, return it, or store it where its owner frees it; an ignore with a reason is the exception.
