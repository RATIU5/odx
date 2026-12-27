rule:       bounds-check-directive
ignorable:  yes
why:        Bounds and type assertion checks follow the build's flags, not a directive that changes them for one block.
fix:        Remove the directive; only a bounds check directive can be ignored, with a reason.
