rule:       loop-bound
ignorable:  yes
why:        A loop with no visible bound can run forever, so its exit must be argued.
fix:        Give the loop a bound (a range, a counter limit or a condition on a bounded value); an ignore with a reason saying why it ends is the exception.
