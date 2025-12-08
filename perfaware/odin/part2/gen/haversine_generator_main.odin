package main

import "../haversine"
import "core:encoding/endian"
import "core:encoding/json"
import "core:fmt"
import "core:io"
import "core:mem"
import "core:math"
import "core:math/bits"
import "core:os"
import "core:strconv"
import "core:strings"

pow := math.pow_f64

Random_Series :: struct
{
    a, b, c, d: u64
}

Coordinate :: struct
{
    x0, y0, x1, y1: f64
}

Coordinates :: struct
{
    pairs: []Coordinate
}

// RHS of bit shift operator must be unsigned integer
rotate_left :: proc(v: u64, shift: uint) -> (result: u64)
{
    result = ((v << shift) | (v >> (64 - shift)))
    return result
}

random_u64 :: proc(series: ^Random_Series) -> (d: u64)
{
    a, b, c := series.a, series.b, series.c; d = series.d 

    e := a - rotate_left(b, 27)

    a = b ~ rotate_left(c, 17)
    b = c + d
    c = d + e
    d = e + a

    series.a, series.b, series.c, series.d = a, b, c, d

    return d
}

seed :: proc(value: u64) -> (series: Random_Series)
{
    /** 
      * Original note from casey: This is the seed pattern for JSF generators, 
      *  as per the original post.
     **/

    series.a, series.b, series.c, series.d = 0xf1ea5eed, value, value, value

    for _ in 0..<20
    {
        random_u64(&series)
    }

    return series
}

random_in_range :: proc(
    series: ^Random_Series, _min: f64, _max: f64,
) -> (result: f64)
{
    t: f64 = (cast(f64) random_u64(series)) / (cast(f64) bits.U64_MAX)
    result = (1.0 - t) * _min + t * _max

    return result
}

open :: proc(pair_count: u64, label: string, extension: string) -> (
    os.Handle, os.Error,
) {
    temp: [256]u8

    temp_filename := fmt.bprintf(
        temp[:], "data_%d_%s.%s", pair_count, label, extension,
    )

    return os.open(temp_filename, os.O_CREATE | os.O_APPEND | os.O_RDWR, 0o666)
}

random_degree :: proc(
    series: ^Random_Series, center: f64, radius: f64, max_allowed: f64,
) -> (Result: f64)
{
    min_val := center - radius
    if min_val < -max_allowed
    {
        min_val = -max_allowed
    }

    max_val := center + radius
    if max_val > max_allowed
    {
        max_val = max_allowed
    }

    Result = random_in_range(series, min_val, max_val)

    return Result
}

main :: proc()
{
    if len(os.args) != 4
    {
        fmt.fprintfln(
            os.stderr,
            "Usage: %s [uniform / cluster] [random seed] [# of coordinate pairs to generate]",
            os.args[0],
        )

        return;
    }

    cluster_count_left: u64 = bits.U64_MAX

    max_allowed_x, max_allowed_y: f64 = 180, 90

    x_center, y_center, x_radius, y_radius := f64(0), f64(0), max_allowed_x, max_allowed_y

    method := os.args[1]

    if strings.compare(method, "cluster") == 0
    {
        cluster_count_left = 0
    }
    else if strings.compare(method, "uniform") != 0
    {
        method = "uniform";
        fmt.fprintfln(os.stderr, "WARNING: Unrecognized method name. Using 'uniform'.")
    }

    seed_value, ok := strconv.parse_u64_of_base(os.args[2], 10)
    if !ok
    {
        fmt.fprintfln(os.stderr, "ERROR: invalid seed value %s", os.args[2])
        return
    }
    series := seed(seed_value)

    max_pair_count: u64 = 1 << 34
    pair_count: u64
    pair_count, ok = strconv.parse_u64_of_base(os.args[3], 10)
    if !ok 
    {
        fmt.fprintfln(os.stderr, "ERROR: invalid pair count value %s", os.args[3])
    }
    if pair_count >= max_pair_count
    {
        fmt.fprintfln(
            os.stderr,
            "ERROR: to avoid accidentally generating massive file, # of pairs must be less than %d.",
            max_pair_count,
        )
        return
    }

    cluster_count_max := 1 + (pair_count / 64)

    flex_json, write_err := open(pair_count, "flex", "json")
    if write_err != os.ERROR_NONE
    {
        fmt.fprintln(os.stderr, "ERROR: failed to create or open flex.json.")
        return
    }
    haver_answers: os.Handle
    haver_answers, write_err = open(pair_count, "haveranswer", "f64")
    if write_err != os.ERROR_NONE
    {
        fmt.fprintln(os.stderr, "ERROR: failed to create or open haveranswer.f64")
    }

    haversine_coords: Coordinates = {}
    alloc_err: mem.Allocator_Error
    haversine_coords.pairs, alloc_err = make_slice(
        []Coordinate, pair_count, context.temp_allocator
    )
    // let os clean it up

    _sum: f64 = 0
    _sum_coef: f64 = 1.0 / (cast(f64) pair_count)
    for pair_index: u64 = 0; pair_index < pair_count; pair_index += 1
    {
        if (cluster_count_left == 0)
        {
            x_center = random_in_range(&series, -max_allowed_x, max_allowed_x)
            y_center = random_in_range(&series, -max_allowed_y, max_allowed_y)
            x_radius = random_in_range(&series, 0, max_allowed_x)
            y_radius = random_in_range(&series, 0, max_allowed_y)
        }
        cluster_count_left -= 1

        x0: f64 = random_degree(&series, x_center, x_radius, max_allowed_x)
        y0: f64 = random_degree(&series, y_center, y_radius, max_allowed_y)
        x1: f64 = random_degree(&series, x_center, x_radius, max_allowed_x)
        y1: f64 = random_degree(&series, y_center, y_radius, max_allowed_y)

        haversine_coords.pairs[pair_index] = { x0 = x0, y0 = y0, x1 = x1, y1 = y1 }

        earth_radius: f64 = 6372.8
        haversine_distance := haversine.reference_haversine(x0, y0, x1, y1, earth_radius)

        _sum += _sum_coef * haversine_distance;

        buf: [size_of(f64)]u8
        if !endian.put_f64(buf[:], .Little, haversine_distance)
        {
            fmt.fprintln(os.stderr, "ERROR: failed to encode haversine distance")
            return
        }

        _, write_err = os.write(haver_answers, buf[:])
        if write_err != os.ERROR_NONE
        {
            fmt.fprintln(os.stderr, "ERROR: failed to write haversine distance")
            return
        }
    }

    raw_haversine_coords_data, json_err := json.marshal(
        haversine_coords,
        {
            pretty = true,
            use_spaces = true,
            spaces = 4,
        },
        context.temp_allocator,
    )
    switch e in json_err
    {
    case json.Marshal_Data_Error:
        if e != json.Marshal_Data_Error.None
        {
            fmt.fprintln(os.stderr, "MARSHAL DATA ERROR: failed to marshal haversine coordinates")
            return
        }
    case io.Error:
        if e != io.Error.None
        {
            fmt.fprintln(os.stderr, "IO ERROR: failed to marshal haversine coordinates")
            return
        }
    }
    _, write_err = os.write(flex_json, raw_haversine_coords_data)
    if write_err != os.ERROR_NONE
    {
        fmt.fprintln(os.stderr, "ERROR: failed to write haversine coordinates")
        return
    }

    buf: [size_of(f64)]u8
    if !endian.put_f64(buf[:], .Little, _sum)
    {
        fmt.fprintln(os.stderr, "ERROR: failed to encode sum")
        return
    }

    _, write_err = os.write(haver_answers, buf[:])
    if write_err != os.ERROR_NONE
    {
        fmt.fprintln(os.stderr, "ERROR: failed to write sum")
        return
    }

    fmt.fprintfln(os.stdout, "Method: %s",          method   )
    fmt.fprintfln(os.stdout, "Random seed: %d",     seed_value)
    fmt.fprintfln(os.stdout, "Pair count: %d",      pair_count)
    fmt.fprintfln(os.stdout, "Expected sum: %.16f", _sum      )

    if err := os.close(flex_json); err != os.ERROR_NONE
    {
        fmt.fprintln(os.stderr, "ERROR: failed to close JSON file")
        return
    }
    if err := os.close(haver_answers); err != os.ERROR_NONE
    {
        fmt.fprintln(os.stderr, "ERROR: failed to close haversine file")
        return
    }
}
