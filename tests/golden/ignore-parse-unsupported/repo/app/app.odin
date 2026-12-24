// odx:ignore parse-unsupported odin's parser rejects what the compiler accepts
package app

f :: proc() {
    defer _ = #branch_location
}
