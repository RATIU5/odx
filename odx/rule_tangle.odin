package odx

import "base:runtime"
import "core:fmt"
import "core:slice"
import "core:strings"

TANGLE_LIMIT :: 7
#assert(TANGLE_LIMIT >= 1)

Tangle_Decl :: struct {
    name:          string,
    path:          string,
    key:           Decl_Key,
    package_index: u32,
    line:          u32,
    col:           u32,
    is_type:       bool,
}

Tangle_Graph :: struct {
    decls:    [dynamic]Tangle_Decl,
    declared: map[Decl_Key]u32,
    edges:    map[[2]u32]struct{},
}

Tangles :: struct {
    node_of: []u32,
    comp:    []u32,
    sizes:   []u32,
}

@(require_results)
tangle_graph :: proc(packages: []Package, allocator: runtime.Allocator) -> (graph: Tangle_Graph) {
    graph.decls = make([dynamic]Tangle_Decl, allocator)
    graph.declared = make(map[Decl_Key]u32, 0, allocator)
    graph.edges = make(map[[2]u32]struct{}, 0, allocator)
    for p, i in packages {
        for file in p.files {
            if is_source_to_judge(file) {
                add_nodes(&graph, u32(i), file)
            }
        }
    }
    return
}

@(private = "file")
add_nodes :: proc(graph: ^Tangle_Graph, package_index: u32, file: Source_File) {
    of_decl := make([]i32, len(file.ir.decls), context.temp_allocator)
    for d, i in file.ir.decls {
        of_decl[i] = -1
        skipped := d.kind == .Proc_Group || d.kind == .Foreign_Block || d.kind == .Other
        if d.parent != NO_DECL || d.is_test || skipped || d.name == "_" {
            continue
        }
        nominal := d.kind == .Struct || d.kind == .Union || d.kind == .Enum || d.is_distinct
        of_decl[i] = i32(len(graph.decls))
        graph.declared[{file.path, d.name_offset}] = u32(len(graph.decls))
        _, _ = append(
            &graph.decls,
            Tangle_Decl {
                name = d.name,
                path = file.path,
                key = {file.path, d.start},
                package_index = package_index,
                line = d.first_line,
                col = d.col,
                is_type = nominal && d.kind != .Var,
            },
        )
    }
    for member in file.ir.members {
        assert(member.owner < u32(len(of_decl)))
        owner := of_decl[member.owner]
        if owner >= 0 && member.name != "" && member.name != "_" {
            graph.declared[{file.path, member.offset}] = u32(owner)
        }
    }
}

add_tangle_edges :: proc(
    graph: ^Tangle_Graph,
    owners: map[string]File_Owner,
    pkg: Package,
    sem: Semantics,
    root: string,
) {
    for file in pkg.files {
        if !is_source_to_judge(file) {
            continue
        }
        sem_id, mapped := sem_file_index(sem, root, file)
        if !mapped {
            continue
        }
        for name in file.ir.names {
            assert(name.owner < u32(len(file.ir.decls)))
            owner := file.ir.decls[name.owner]
            from, known := graph.declared[{file.path, owner.name_offset}]
            if !known {
                continue
            }
            for i := ref_index(sem, sem_id, name.offset); i < u32(len(sem.refs)); i += 1 {
                ref := sem.refs[i]
                if ref.file != sem_id || ref.offset != name.offset {
                    break
                }
                add_edge(graph, owners, from, sem, sem.entities[ref.entity])
            }
        }
    }
}

@(private = "file")
add_edge :: proc(
    graph: ^Tangle_Graph,
    owners: map[string]File_Owner,
    from: u32,
    sem: Semantics,
    e: Sem_Entity,
) {
    if e.file == NO_SEMANTIC {
        return
    }
    file, owned := owners[sem.files[e.file]]
    if !owned {
        return
    }
    to, known := graph.declared[{file.path, e.offset}]
    assert(from < u32(len(graph.decls)))
    if known && to != from && graph.decls[to].package_index == graph.decls[from].package_index {
        graph.edges[{from, to}] = {}
    }
}

@(require_results)
find_tangles :: proc(
    graph: Tangle_Graph,
    facts: Field_Facts,
    allocator: runtime.Allocator,
) -> (
    tangles: Tangles,
) {
    count := u32(len(graph.decls))
    assert(u32(len(graph.declared)) >= count)
    tangles.node_of = make([]u32, count, allocator)
    for d, i in graph.decls {
        tangles.node_of[i] = u32(i)
        owned := facts.procs[d.key].owned
        if owned == {} {
            continue
        }
        type, known := graph.declared[owned]
        if known && graph.decls[type].is_type {
            tangles.node_of[i] = type
        }
    }
    lists := make([][dynamic]u32, count, allocator)
    for &list in lists {
        list = make([dynamic]u32, allocator)
    }
    for edge in graph.edges {
        assert(edge.x < count)
        assert(edge.y < count)
        from, to := tangles.node_of[edge.x], tangles.node_of[edge.y]
        if from != to {
            _, _ = append(&lists[from], to)
        }
    }
    adj := make([][]u32, count, allocator)
    for list, i in lists {
        adj[i] = list[:]
    }
    tangles.comp = strongly_connected(adj, allocator)
    tangles.sizes = make([]u32, count, allocator)
    for node, i in tangles.node_of {
        if node == u32(i) {
            tangles.sizes[tangles.comp[i]] += 1
        }
    }
    return
}

@(require_results)
tangled_types :: proc(
    graph: Tangle_Graph,
    tangles: Tangles,
    allocator: runtime.Allocator,
) -> map[Decl_Key]u32 {
    types := make(map[Decl_Key]u32, 0, allocator)
    for d, i in graph.decls {
        assert(i < len(tangles.comp))
        comp := tangles.comp[i]
        if d.is_type && tangles.node_of[i] == u32(i) && tangles.sizes[comp] > 1 {
            types[d.key] = comp
        }
    }
    return types
}

add_tangle_findings :: proc(
    packages: []Package,
    result: ^Result,
    graph: Tangle_Graph,
    tangles: Tangles,
    scratch: runtime.Allocator,
) {
    members := make(map[u32][dynamic]Tangle_Decl, 0, scratch)
    for d, i in graph.decls {
        assert(i < len(tangles.comp))
        comp := tangles.comp[i]
        if tangles.node_of[i] != u32(i) || tangles.sizes[comp] <= TANGLE_LIMIT {
            continue
        }
        list := members[comp] or_else make([dynamic]Tangle_Decl, scratch)
        _, _ = append(&list, d)
        members[comp] = list
    }
    for _, list in members {
        slice.sort_by(list[:], proc(a, b: Tangle_Decl) -> bool {
            return a.name < b.name || a.name == b.name && a.path < b.path
        })
        first := list[0]
        finding := Finding {
            path    = first.path,
            line    = first.line,
            col     = first.col,
            rule    = .Tangle,
            message = tangle_message(list[:], scratch),
        }
        assert(first.package_index < u32(len(packages)))
        add_rule_finding(result, &packages[first.package_index], finding)
    }
}

@(private = "file", require_results)
tangle_message :: proc(members: []Tangle_Decl, scratch: runtime.Allocator) -> string {
    names := strings.builder_make(scratch)
    for member, i in members {
        if i > 0 {
            _, _ = strings.write_string(&names, ", ")
        }
        fmt.sbprintf(&names, "`%s`", member.name)
    }
    return fmt.aprintf(
        "%d declarations know each other in a circle: %s",
        len(members),
        strings.to_string(names),
        allocator = context.allocator,
    )
}
