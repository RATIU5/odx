rule:       field-leak
ignorable:  yes
why:        A field that other code writes can't keep the rules that the type's own procs keep.
fix:        Add a proc on the type that makes the change; an ignore with a reason is the exception.
