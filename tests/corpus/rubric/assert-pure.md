rule:       assert-pure
ignorable:  yes
why:        Asserts can be compiled out, so a call in one that changes state makes the program behave differently with asserts off.
fix:        Make the call before the assert and assert on its result; an ignore with a reason is the exception.
