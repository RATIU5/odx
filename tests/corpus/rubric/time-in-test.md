rule:       time-in-test
ignorable:  yes
why:        A test that waits on or reads the real clock is slow or flaky, and sleeping is a common cure for flakiness that hides the race.
fix:        Inject a clock parameter or wait on a sync primitive; an ignore with a reason is the exception.
