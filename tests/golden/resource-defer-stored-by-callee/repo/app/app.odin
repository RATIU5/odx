package app

import "base:intrinsics"
import "core:container/queue"
import "core:mem"
import "core:strings"
import "core:sync"
import "core:sync/chan"
import "core:thread"

Registry :: struct {
    names: [dynamic]string,
}

register :: proc(r: ^Registry, name: string) {
    append(&r.names, name)
}

release :: proc(p: rawptr) {
    free(p, context.allocator)
}

registered :: proc(r: ^Registry, s: string) {
    c := strings.clone(s, context.allocator)
    register(r, c)
}

queued :: proc(q: ^queue.Queue(string), s: string) {
    c := strings.clone(s, context.allocator)
    _, _ = queue.push_back(q, c)
}

backed :: proc(arena: ^mem.Arena) {
    backing := make([]byte, 1024, context.allocator)
    mem.arena_init(arena, backing)
}

threaded :: proc() {
    data := new(i64, context.allocator)
    thread.run_with_data(data, release)
}

written :: proc(b: ^strings.Builder, s: string) {
    c := strings.clone(s, context.allocator)
    strings.write_string(b, c)
}

Box :: struct {
    data: []u8,
}

peek :: proc(data: []u8) {
    _ = len(data)
}

keep :: proc(box: ^Box, data: []u8) {
    box.data = data
}

fill :: proc(box: ^Box, data: []u8) {
    peek(data)
    peek(data)
    peek(data)
    peek(data)
    peek(data)
    peek(data)
    peek(data)
    keep(box, data)
}

kept_after_repeats :: proc(box: ^Box) {
    data := make([]u8, 4, context.allocator)
    fill(box, data)
}

show :: proc(data: []u8) {
    peek(data)
    peek(data)
    peek(data)
    peek(data)
    peek(data)
    peek(data)
    peek(data)
    peek(data)
    peek(data)
}

only_shown :: proc() {
    data := make([]u8, 4, context.allocator)
    defer show(data)
}

Job :: struct {
    id: u32,
}

Slot :: struct {
    head: ^Job,
}

stored_atomically :: proc(s: ^Slot) {
    job := new(Job, context.allocator)
    sync.atomic_store(&s.head, job)
}

exchanged_atomically :: proc(s: ^Slot) {
    job := new(Job, context.allocator)
    _ = sync.atomic_exchange_explicit(&s.head, job, .Release)
}

swapped_in :: proc(s: ^Slot) {
    job := new(Job, context.allocator)
    _, _ = sync.atomic_compare_exchange_strong(&s.head, nil, job)
}

only_compared :: proc(s: ^Slot) {
    job := new(Job, context.allocator)
    _, _ = sync.atomic_compare_exchange_strong(&s.head, job, nil)
}

publish :: proc(s: ^Slot, job: ^Job) {
    sync.atomic_store(&s.head, job)
}

published_by_a_callee :: proc(s: ^Slot) {
    job := new(Job, context.allocator)
    publish(s, job)
}

sent :: proc(c: chan.Chan([]u8)) {
    b := make([]u8, 3, context.allocator)
    _ = chan.send(c, b)
}

tried :: proc(c: chan.Chan(^Job)) {
    job := new(Job, context.allocator)
    _ = chan.try_send(c, job)
}

inserted :: proc(m: ^map[string]^Job) {
    job := new(Job, context.allocator)
    _ = map_insert(m, "a", job)
}

copied_in :: proc(slots: []^Job) {
    job := new(Job, context.allocator)
    _ = copy(slots, []^Job{job})
}

pointer_copied :: proc(slot: rawptr) {
    job := new(Job, context.allocator)
    _ = mem.copy(slot, &job, size_of(job))
}

contents_copied :: proc(out: []u8) {
    data := make([]u8, 4, context.allocator)
    _ = copy(out, data)
}

bytes_copied :: proc(out: rawptr) {
    data := make([]u8, 4, context.allocator)
    _ = mem.copy(out, &data[0], len(data))
}

stored_by_intrinsic :: proc(s: ^Slot) {
    job := new(Job, context.allocator)
    intrinsics.atomic_store(&s.head, job)
}
