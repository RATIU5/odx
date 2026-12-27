rule:       assert-split
ignorable:  yes
why:        An assert with && hides which condition failed, so each condition gets its own assert.
fix:        Write one assert per condition; an ignore with a reason is the exception.
