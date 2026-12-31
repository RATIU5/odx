#+feature dynamic-literals
package app

f :: proc() {
    defer _ = 1 +
}
