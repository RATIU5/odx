rule:       struct-size-assert
ignorable:  yes
why:        A packed struct's layout is a contract with disk, wire or hardware and changes silently when a field changes.
fix:        Add `#assert(size_of(NAME) == N)` in the package.
