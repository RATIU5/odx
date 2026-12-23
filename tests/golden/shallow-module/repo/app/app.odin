package app

import "../few"
import "../typed"
import "../wide"

run :: proc() {
    wide.open()
    wide.close()
    wide.read()
    wide.write()
    wide.flush()
    wide.seek()
    wide.size()
    wide.sync()
    typed.open(nil)
    typed.close(nil)
    typed.read(nil)
    typed.write(nil)
    typed.push(nil)
    typed.pop(nil)
    typed.peek(nil)
    typed.clear(nil)
    few.open()
    few.close()
    few.read()
    few.write()
    few.flush()
    few.seek()
    few.size()
}
