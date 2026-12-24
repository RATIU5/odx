package other

Clock :: struct {
    sleep: proc(n: i64),
}

@(test)
no_time_import :: proc() {
    time := Clock {
        sleep = proc(n: i64) {},
    }
    time.sleep(1)
}
