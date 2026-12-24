package odx

import "core:sys/posix"
import "core:testing"

@(test)
closed_standard_streams_are_filled_and_stay_unwritable :: proc(t: ^testing.T) {
    child := posix.fork()
    if child == 0 {
        for fd in posix.FD(0) ..= posix.STDERR_FILENO {
            posix.close(fd)
        }
        open_standard_streams()
        ends: [2]posix.FD
        byte: [1]u8
        piped := posix.pipe(&ends) == .OK && min(ends[0], ends[1]) > posix.STDERR_FILENO
        read_ends := posix.read(posix.STDIN_FILENO, &byte[0], 1) == 0
        out_refused := posix.write(posix.STDOUT_FILENO, &byte[0], 1) < 0
        err_refused := posix.write(posix.STDERR_FILENO, &byte[0], 1) < 0
        posix._exit(0 if piped && read_ends && out_refused && err_refused else 1)
    }
    testing.expect(t, child > 0)
    status: i32
    testing.expect_value(t, posix.waitpid(child, &status, {}), child)
    testing.expect(t, posix.WIFEXITED(status))
    testing.expect_value(t, posix.WEXITSTATUS(status), 0)
}
