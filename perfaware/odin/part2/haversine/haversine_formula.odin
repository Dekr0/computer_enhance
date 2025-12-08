package haversine

import "core:math"

sin := math.sin_f64
cos := math.cos_f64
asin := math.asin_f64
sqrt := math.sqrt_f64

square :: proc(a: f64) -> (result: f64)
{
    result = a * a
    return result
}

radians_from_degrees :: proc(degrees: f64) -> (result: f64)
{
    result = 0.01745329251994329577 * degrees
    return result
}

// EarthRadius is generally expected to be 6372.8
reference_haversine :: proc(
    x0: f64, y0: f64, x1: f64, y1: f64, earth_radius: f64,
) -> (result: f64)
{
    /**
     * Original note from casey: This is not meant to be a "good" way to
     * calculate the Haversine distance.
     * Instead, it attempts to follow, as closely as possible, the formula used
     * in the real-world question on which these homework exercises are loosely
     * based.
    **/

    lat1, lat2, lon1, lon2 := y0, y1, x0, x1

    d_lat, d_lon := radians_from_degrees(lat2 - lat1), radians_from_degrees(lon2 - lon1)

    lat1, lat2 = radians_from_degrees(lat1), radians_from_degrees(lat2)

    a := square(sin(d_lat / 2.0)) + cos(lat1) * cos(lat2) * square(sin(d_lon / 2))
    c := 2.0 * asin(sqrt(a))

    result = earth_radius * c;

    return result
}
