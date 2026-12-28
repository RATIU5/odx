rule:       assert-on-error
ignorable:  yes
why:        An assert can be compiled out, so it must not guard a failure that can happen in production.
fix:        Use ensure, or handle the error; an ignore with a reason is the exception.
