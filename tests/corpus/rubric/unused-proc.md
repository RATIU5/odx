rule:       unused-proc
ignorable:  yes
why:        A proc that nothing but tests calls, or that no package calls, is code to read and keep working for no caller.
fix:        Delete it, or call it from the code that needs it; an ignore with a reason is the exception.
