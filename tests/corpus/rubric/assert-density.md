rule:       assert-density
ignorable:  yes
why:        Operations that index, calculate or dereference are where a wrong assumption turns into a wrong answer, so each proc doing many of them states what it assumes.
fix:        Add an `assert` for an invariant of your own code, or an `ensure` for something that must hold in every build; an ignore with a reason is the exception.
