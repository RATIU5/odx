package odx

import "base:runtime"
import "core:fmt"
import "core:slice"
import "core:strings"

@(private = "file")
MAX_PATH_HOPS :: 6
#assert(MAX_PATH_HOPS >= 2)

@(private = "file")
Call_Frame :: struct {
    node: u32,
    next: u32,
}

@(private = "file")
Proc_Ref :: struct {
    file: u32,
    decl: u32,
}

check_recursion :: proc(packages: []Package, scratch: runtime.Allocator) {
    for &pkg in packages {
        procs := make([dynamic]Proc_Ref, scratch)
        names := make([dynamic]string, scratch)
        by_name := make(map[string]u32, 0, scratch)
        for file, fi in pkg.files {
            if !file.parsed || file.ir.degraded {
                continue
            }
            for d, di in file.ir.decls {
                if d.kind != .Proc || !d.has_body || d.parent != NO_DECL {
                    continue
                }
                if d.name not_in by_name {
                    by_name[d.name] = u32(len(procs))
                }
                _, _ = append(&procs, Proc_Ref{u32(fi), u32(di)})
                _, _ = append(&names, d.name)
            }
        }
        assert(len(names) == len(procs))
        edges := make([][]u32, len(procs), scratch)
        for ref, i in procs {
            edges[i] = callees(pkg.files[ref.file].ir, ref.decl, by_name, scratch)
        }
        for path, i in cycle_paths(names[:], edges, scratch) {
            if path == "" {
                continue
            }
            file := &pkg.files[procs[i].file]
            d := file.ir.decls[procs[i].decl]
            message := fmt.aprintf(
                "`%s` is recursive: %s",
                d.name,
                path,
                allocator = file.findings.allocator,
            )
            finding := Finding {
                path    = file.path,
                line    = d.first_line,
                col     = d.col,
                rule    = .No_Recursion,
                message = message,
            }
            add_file_finding(file, finding)
        }
    }
}

@(private = "file", require_results)
callees :: proc(
    ir: IR_File,
    decl: u32,
    by_name: map[string]u32,
    allocator: runtime.Allocator,
) -> []u32 {
    d := ir.decls[decl]
    items := ir.items[d.first_item:d.first_item + d.item_count]
    found := make([dynamic]u32, allocator)
    for item in items {
        target, is_proc := by_name[item.name]
        if item.kind == .Call && is_proc && !is_shadowed(items, item) {
            _, _ = append(&found, target)
        }
    }
    return found[:]
}

@(private = "file", require_results)
is_shadowed :: proc(items: []IR_Item, call: IR_Item) -> bool {
    for item in items {
        if item.name != call.name {
            continue
        }
        if item.kind == .Param ||
           item.kind == .Declared && item.offset < call.offset && call.offset < item.scope_end {
            return true
        }
    }
    return false
}

@(require_results)
cycle_paths :: proc(names: []string, edges: [][]u32, allocator: runtime.Allocator) -> []string {
    n := u32(len(names))
    paths := make([]string, n, allocator)
    adj := sorted_edges(names, edges, allocator)
    comp := strongly_connected(adj, allocator)
    sizes := make([]u32, n, allocator)
    for c in comp {
        sizes[c] += 1
    }
    visited := make([]u32, n, allocator)
    for i in 0 ..< n {
        if sizes[comp[i]] > 1 || slice.contains(adj[i], i) {
            paths[i] = cycle_text(names, adj, comp, visited, i, allocator)
        }
    }
    return paths
}

@(private = "file", require_results)
sorted_edges :: proc(names: []string, edges: [][]u32, allocator: runtime.Allocator) -> [][]u32 {
    adj := make([][]u32, len(edges), allocator)
    by_name := names
    for list, i in edges {
        sorted := slice.clone(list, allocator)
        slice.sort_by_with_data(sorted, proc(x, y: u32, data: rawptr) -> bool {
                names := (^[]string)(data)^
                return names[x] < names[y] || (names[x] == names[y] && x < y)
            }, &by_name)
        adj[i] = slice.unique(sorted)
    }
    return adj
}

@(require_results)
strongly_connected :: proc(adj: [][]u32, allocator: runtime.Allocator) -> []u32 {
    n := u32(len(adj))
    index := make([]u32, n, allocator)
    low := make([]u32, n, allocator)
    comp := make([]u32, n, allocator)
    on_stack := make([]bool, n, allocator)
    open := make([dynamic]u32, allocator)
    frames := make([dynamic]Call_Frame, allocator)
    visited, components := u32(0), u32(0)
    for root in 0 ..< n {
        if index[root] != 0 {
            continue
        }
        visited += 1
        index[root], low[root] = visited, visited
        on_stack[root] = true
        _, _ = append(&open, root)
        _, _ = append(&frames, Call_Frame{root, 0})
        for len(frames) > 0 {
            frame := &frames[len(frames) - 1]
            v := frame.node
            if frame.next < u32(len(adj[v])) {
                w := adj[v][frame.next]
                assert(w < n)
                frame.next += 1
                if index[w] == 0 {
                    visited += 1
                    index[w], low[w] = visited, visited
                    on_stack[w] = true
                    _, _ = append(&open, w)
                    _, _ = append(&frames, Call_Frame{w, 0})
                } else if on_stack[w] {
                    low[v] = min(low[v], index[w])
                }
                continue
            }
            if low[v] == index[v] {
                // odx:ignore loop-bound pops the component stack and ends at the component root
                for {
                    w := pop(&open)
                    on_stack[w] = false
                    comp[w] = components
                    if w == v {
                        break
                    }
                }
                components += 1
            }
            pop(&frames)
            if len(frames) > 0 {
                parent := frames[len(frames) - 1].node
                low[parent] = min(low[parent], low[v])
            }
        }
    }
    return comp
}

@(private = "file", require_results)
cycle_text :: proc(
    names: []string,
    adj: [][]u32,
    comp, visited: []u32,
    start: u32,
    allocator: runtime.Allocator,
) -> string {
    assert(len(comp) == len(adj))
    assert(len(visited) == len(adj))
    assert(len(names) == len(adj))
    assert(start < u32(len(adj)))
    frames := make([dynamic]Call_Frame, allocator)
    _, _ = append(&frames, Call_Frame{start, 0})
    visited[start] = start + 1
    for len(frames) > 0 {
        frame := &frames[len(frames) - 1]
        if frame.next == u32(len(adj[frame.node])) {
            pop(&frames)
            continue
        }
        w := adj[frame.node][frame.next]
        frame.next += 1
        if w == start {
            break
        }
        if comp[w] == comp[start] && visited[w] != start + 1 {
            visited[w] = start + 1
            _, _ = append(&frames, Call_Frame{w, 0})
        }
    }
    text := strings.builder_make(allocator)
    for frame in frames[:min(len(frames), MAX_PATH_HOPS + 1)] {
        _, _ = strings.write_string(&text, names[frame.node])
        _, _ = strings.write_string(&text, " -> ")
    }
    _, _ = strings.write_string(&text, "..." if len(frames) > MAX_PATH_HOPS else names[start])
    return strings.to_string(text)
}
