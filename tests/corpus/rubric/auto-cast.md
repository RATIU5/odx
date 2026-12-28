rule:       auto-cast
ignorable:  yes
why:        auto_cast hides the target type, so a reader can't see what the conversion does.
fix:        Name the type, as cast(T)x or T(x); an ignore with a reason is the exception.
