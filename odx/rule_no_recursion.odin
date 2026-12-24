package odx

import "base:runtime"
import "core:fmt"
import "core:slice"
import "core:strings"

@(private = "file")
PATH_HOPS_MAX :: 6
#assert(PATH_HOPS_MAX >= 2)

@(private = "file")
Call_Frame :: struct {
    node: u32,
    next: u32,
}

@(private = "file")
Proc_At :: struct {
    file: u32,
    at:   u32,
}

Name_At :: struct {
    file:   u32,
    offset: u32,
}

@(private = "file")
Call_Site :: struct {
    caller:   u32,
    item:     u32,
    resolved: bool,
}

@(private = "file")
Call_Edge :: struct {
    from: u32,
    to:   u32,
}

Recursion :: struct {
    procs:    [dynamic]Proc_At,
    declared: map[Name_At]u32,
    named:    map[string][dynamic]u32,
    calls:    [dynamic]Call_Site,
    edges:    [dynamic]Call_Edge,
    ends:     [dynamic]u32,
}

@(require_results)
recursion_graph :: proc(pkg: Package, allocator: runtime.Allocator) -> (graph: Recursion) {
    graph.procs = make([dynamic]Proc_At, allocator)
    graph.declared = make(map[Name_At]u32, 0, allocator)
    graph.named = make(map[string][dynamic]u32, 0, allocator)
    graph.calls = make([dynamic]Call_Site, allocator)
    graph.edges = make([dynamic]Call_Edge, allocator)
    graph.ends = make([dynamic]u32, allocator)
    for file, fi in pkg.files {
        if !file.parsed || file.ir.degraded {
            continue
        }
        first := u32(len(graph.procs))
        for p, i in file.ir.procs {
            node := u32(len(graph.procs))
            graph.declared[{u32(fi), p.name_offset}] = node
            if p.name not_in graph.named {
                graph.named[p.name] = make([dynamic]u32, allocator)
            }
            _, _ = append(&graph.named[p.name], node)
            _, _ = append(&graph.procs, Proc_At{u32(fi), u32(i)})
        }
        for item, i in file.ir.items {
            if item.kind != .Call {
                continue
            }
            if at, inside := enclosing_proc(file.ir.procs[:], item.offset); inside {
                _, _ = append(&graph.calls, Call_Site{first + at, u32(i), false})
            }
        }
    }
    return
}

@(private = "file", require_results)
enclosing_proc :: proc(procs: []IR_Proc, offset: u32) -> (at: u32, inside: bool) {
    #reverse for p, i in procs {
        if p.start <= offset && offset < p.end {
            return u32(i), true
        }
    }
    return 0, false
}

add_recursion_edges :: proc(
    graph: ^Recursion,
    pkg: Package,
    sem: Semantics,
    root: string,
    allocator: runtime.Allocator,
) {
    assert(len(graph.procs) == len(graph.declared))
    ids := make([]u32, len(pkg.files), allocator)
    files := make(map[u32]u32, len(pkg.files), allocator)
    for file, i in pkg.files {
        id, mapped := sem_file_index(sem, root, file)
        ids[i] = id if mapped else NO_SEMANTIC
        if mapped {
            files[id] = u32(i)
        }
    }
    for &call in graph.calls {
        file := graph.procs[call.caller].file
        id := ids[file]
        offset := pkg.files[file].ir.items[call.item].ident_offset
        if id == NO_SEMANTIC || offset == NO_OFFSET {
            continue
        }
        for i := ref_index(sem, id, offset); i < u32(len(sem.refs)); i += 1 {
            ref := sem.refs[i]
            if ref.file != id || ref.offset != offset {
                break
            }
            call.resolved = true
            e := sem.entities[ref.entity]
            if e.kind != .Procedure || e.file == NO_SEMANTIC {
                continue
            }
            target_file, in_package := files[e.file]
            if !in_package {
                continue
            }
            if target, known := graph.declared[{target_file, e.offset}]; known {
                _, _ = append(&graph.edges, Call_Edge{call.caller, target})
            }
        }
    }
    _, _ = append(&graph.ends, u32(len(graph.edges)))
}

add_recursion_findings :: proc(
    found: ^[dynamic]Finding,
    pkg: Package,
    graph: Recursion,
    scratch: runtime.Allocator,
) {
    names := make([]string, len(graph.procs), scratch)
    for ref, i in graph.procs {
        names[i] = pkg.files[ref.file].ir.procs[ref.at].name
    }
    paths := paths_in_any_target(pkg, graph, names, scratch)
    assert(len(paths) == len(graph.procs))
    for path, i in paths {
        if path == "" {
            continue
        }
        file := pkg.files[graph.procs[i].file]
        p := file.ir.procs[graph.procs[i].at]
        message := fmt.aprintf(
            "`%s` is recursive: %s",
            p.name,
            path,
            allocator = context.allocator,
        )
        finding := Finding {
            path    = file.path,
            line    = p.line,
            col     = p.col,
            rule    = .No_Recursion,
            message = message,
        }
        _, _ = append(found, finding)
    }
}

@(private = "file", require_results)
paths_in_any_target :: proc(
    pkg: Package,
    graph: Recursion,
    names: []string,
    scratch: runtime.Allocator,
) -> []string {
    assert(len(names) == len(graph.procs))
    by_name := make([dynamic]Call_Edge, scratch)
    for call in graph.calls {
        if call.resolved {
            continue
        }
        if target, matched := callee_by_name(pkg, graph, call); matched {
            _, _ = append(&by_name, Call_Edge{call.caller, target})
        }
    }
    paths := make([]string, len(names), scratch)
    lists := make([][dynamic]u32, len(names), scratch)
    for &list in lists {
        list = make([dynamic]u32, scratch)
    }
    edges := make([][]u32, len(names), scratch)
    first := u32(0)
    for target in 0 ..< max(len(graph.ends), 1) {
        end := graph.ends[target] if target < len(graph.ends) else first
        for &list in lists {
            clear(&list)
        }
        for part in ([2][]Call_Edge{graph.edges[first:end], by_name[:]}) {
            for edge in part {
                assert(edge.from < u32(len(lists)))
                assert(edge.to < u32(len(lists)))
                _, _ = append(&lists[edge.from], edge.to)
            }
        }
        for list, i in lists {
            edges[i] = list[:]
        }
        for path, i in cycle_paths(names, edges, scratch) {
            if paths[i] == "" {
                paths[i] = path
            }
        }
        first = end
    }
    return paths
}

@(private = "file", require_results)
callee_by_name :: proc(
    pkg: Package,
    graph: Recursion,
    call: Call_Site,
) -> (
    target: u32,
    matched: bool,
) {
    assert(call.caller < u32(len(graph.procs)))
    file := graph.procs[call.caller].file
    ir := pkg.files[file].ir
    item := ir.items[call.item]
    best: Reach
    for node in graph.named[item.name] {
        at := graph.procs[node]
        reach := reach_of(pkg.files[at.file].ir.procs[at.at], at.file == file, item.offset)
        if reach > best || reach == .Local && best == .Local {
            target, best = node, reach
        }
    }
    if best == .None {
        return 0, false
    }
    at := graph.procs[target]
    own := pkg.files[at.file].ir.procs[at.at].decl_end if at.file == file else NO_OFFSET
    return target, !is_shadowed(ir.items[:], item, own)
}

@(private = "file")
Reach :: enum u8 {
    None,
    Package,
    File,
    Local,
}

@(private = "file", require_results)
reach_of :: proc(p: IR_Proc, same_file: bool, offset: u32) -> Reach {
    if p.scope_end != NO_OFFSET {
        visible := same_file && p.name_offset <= offset && offset < p.scope_end
        return .Local if visible else .None
    }
    if same_file {
        return .File
    }
    return .None if p.is_file_private else .Package
}

@(require_results)
is_shadowed :: proc(items: []IR_Item, call: IR_Item, own: u32) -> bool {
    for item in items {
        if item.name != call.name || item.owner != call.owner {
            continue
        }
        if item.kind == .Param {
            return true
        }
        in_scope := item.offset < call.offset && call.offset < item.scope_end
        if item.kind == .Declared && item.offset != own && in_scope {
            return true
        }
    }
    return false
}

@(require_results)
cycle_paths :: proc(names: []string, edges: [][]u32, allocator: runtime.Allocator) -> []string {
    assert(len(names) == len(edges))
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
    for frame in frames[:min(len(frames), PATH_HOPS_MAX + 1)] {
        _, _ = strings.write_string(&text, names[frame.node])
        _, _ = strings.write_string(&text, " -> ")
    }
    _, _ = strings.write_string(&text, "..." if len(frames) > PATH_HOPS_MAX else names[start])
    return strings.to_string(text)
}
