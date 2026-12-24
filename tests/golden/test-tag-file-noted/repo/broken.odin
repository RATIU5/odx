#+test
package main

broken :: proc() {
    x: i64 = "nope"
    _ = x
    undefined_call()
}
