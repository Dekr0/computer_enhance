package main

import "base:runtime"
import "core:mem/virtual"
import "core:fmt"
import "core:log"
import "core:mem"
import "core:os"

Haversine_Pair :: struct
{
    x0, y0, x1, y1: f64
}

read_entire_file :: proc (allocator: mem.Allocator, filename: string) -> (
    result: Buffer, err: union{ os.Error, mem.Allocator_Error },
)
{
    defer mem.free_all(context.temp_allocator)

    f: os.Handle
    f = os.open(filename) or_return
    defer os.close(f)

    stat: os.File_Info
    stat = os.stat(filename, context.temp_allocator) or_return

    result = allocate_buffer(allocator, cast(int) stat.size) or_return

    if _, err = os.read_full(f, result.data); err != nil
    {
        free_buffer(allocator, &result)
        return
    }

    return
}

sum_haversine_distances :: proc(pairs: []Haversine_Pair) -> (sum: f64)
{
    sum = 0

    sum_coef: f64 = 1 / cast(f64) len(pairs)

    for p in pairs {
        earth_radius: f64 = 6372.8
        dist: f64 = reference_haversine(p.x0, p.y0, p.x1, p.y1, earth_radius)
        sum += sum_coef * dist
    }

    return sum
}

main :: proc()
{
    arg_count := len(os.args)
    if arg_count != 2 || arg_count != 3 {
        fmt.fprintfln(os.stderr, "Usage: %s [haversine_input.json]", os.args[0])
        fmt.fprintfln(os.stderr, "     : %s [haversine_input.json] [answers.f64]", os.args[0])
    }

    input_json, read_err := read_entire_file(context.allocator, os.args[1])
    if read_err != nil {
        log.errorf("Failed to read entire file of %s: %s", os.args[1], read_err)
        return
    }

    min_json_pair_encoding: u32 = 6 * 4
    max_pair_count := input_json.count / (cast(int) min_json_pair_encoding)
    if max_pair_count <= 0
    {
        fmt.fprintfln(os.stderr, "ERROR: malformed input JSON")
        return
    }

    pairs, alloc_err := make_slice(
        []Haversine_Pair, max_pair_count, context.allocator,
    )
    if alloc_err != nil
    {
        log.errorf("Failed to allocate storage for haversine pair: %s", alloc_err)
        return
    }

    pair_count: u64
    pair_count, alloc_err = parse_haversine_pairs(
        context.allocator, input_json, u64(max_pair_count), pairs,
    )
    if alloc_err != nil
    {
        log.errorf("Failed to parse haversine pairs: %s", alloc_err)
        return
    }

    sum := sum_haversine_distances(pairs)

    fmt.fprintfln(os.stdout, "Input size: %d", input_json.count)
    fmt.fprintfln(os.stdout, "Pair count: %d", pair_count)
    fmt.fprintfln(os.stdout, "Haversine sum: %.16f", sum)
}
