rule:       unchecked-error
ignorable:  yes
why:        Odin compiles a dropped error or `bool` result, so a failure is silently lost.
fix:        Bind the error and handle it, return it with or_return, or discard it visibly with _ =.
