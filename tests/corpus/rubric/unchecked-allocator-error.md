rule:       unchecked-allocator-error
ignorable:  yes
why:        #optional_allocator_error lets a call drop its error, so a failed allocation goes unnoticed.
fix:        Bind the error and handle it, return it with or_return, or discard it visibly with _ =; an ignore with a reason is the exception.
