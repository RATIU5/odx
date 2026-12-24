package app

import "core:os"

drop_on_windows :: proc() {
    // odx:ignore unchecked-error the file may be gone
    os.remove("y")
}
