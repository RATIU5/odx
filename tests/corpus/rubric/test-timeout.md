rule:       test-timeout
ignorable:  yes
why:        The test runner has no time limit, so one test that never returns hangs the whole run.
fix:        Find the test that doesn't return, or give it testing.set_fail_timeout.
