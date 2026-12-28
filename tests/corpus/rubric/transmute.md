rule:       transmute
ignorable:  yes
why:        transmute reinterprets bits with no check that they make sense as the new type.
fix:        Use a cast, a conversion, or `simd.from_array`; an ignore with a reason is the exception.
