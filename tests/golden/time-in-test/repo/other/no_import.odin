package other

Clock :: struct {
    sleep: proc(n: int),
}

@(test)
no_time_import :: proc() {
    time := Clock {
        sleep = proc(n: int) {},
    }
    time.sleep(1)
}
