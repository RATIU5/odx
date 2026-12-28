rule:       condition-complexity
ignorable:  yes
why:        A condition that joins many operands is hard to read and to test.
fix:        Name the parts or split the condition; an ignore with a reason is the exception.
