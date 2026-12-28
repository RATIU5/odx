rule:       shallow-module
ignorable:  yes
why:        A package that shows as much as it hides gives its callers about as much to learn as it saves them.
fix:        Show fewer procs by joining the steps callers make into one; an ignore with a reason is the exception.
