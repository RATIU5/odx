package app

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
}
