rule:       assert-alias
ignorable:  yes
why:        An assert under another name is not recognised as one, so it slips past every rule that reads asserts.
fix:        Call the assert by its own name; an ignore with a reason is the exception.
