package main

import "base:runtime"
import "core:fmt"
import "core:math"
import "core:mem"

JSON_Token_Type :: enum
{
    Token_End_Of_Stream,
    Token_Error,
    
    Token_Open_Brace,
    Token_Open_Bracket,
    Token_Close_Brace,
    Token_Close_Bracket,
    Token_Comma,
    Token_Colon,
    Token_Semi_Colon,
    Token_String_Literal,
    Token_Number,
    Token_True,
    Token_False,
    Token_Null,
    
    Token_Count,
}

JSON_Token :: struct
{
    type : JSON_Token_Type,
    value: Buffer
}

JSON_Element :: struct
{
    label            :  Buffer,
    value            :  Buffer,
    first_sub_element: ^JSON_Element,
    next_sibling     : ^JSON_Element
}

json_element_print :: proc(element: JSON_Element)
{
    fmt.printfln("element %s: %s",
        element.label.data[:element.label.count],
        element.value.data[:element.value.count],
    )
}

JSON_Parser :: struct
{
    source   : Buffer,
    at       : u64,
    had_error: bool
}

is_json_digit :: proc(source: Buffer, at: u64) -> bool
{
    if is_in_bounds(source, int(at))
    {
        val := source.data[at]
        return val >= '0' && val <= '9'
    }

    return false
}

is_json_whitespace :: proc(source: Buffer, at: u64) -> bool
{
    if is_in_bounds(source, int(at))
    {
        val := source.data[at]
        return val == ' ' || val == '\t' || val == '\n' || val == '\r'
    }
    return false
}

is_parsing :: proc(parser: ^JSON_Parser) -> bool
{
    return !parser.had_error && is_in_bounds(parser.source, int(parser.at))
}

error :: proc(parser: ^JSON_Parser, token: JSON_Token, message: string)
{
    parser.had_error = true
    fmt.panicf("error")
}

parse_keyword :: proc(
    source           :  Buffer,
    at               : ^u64,
    keyword_remaining:  Buffer,
    type             :  JSON_Token_Type,
    result           : ^JSON_Token,
)
{
    if source.count - int(at^) >= keyword_remaining.count
    {
        check := source
        check.data = check.data[at^:]
        check.count = keyword_remaining.count
        if are_equal(check, keyword_remaining)
        {
            result.type = type
            result.value.count += keyword_remaining.count
            at^ += u64(keyword_remaining.count)
        }
    }
}

get_json_token :: proc(parser: ^JSON_Parser, loc := #caller_location) -> JSON_Token
{
    result := JSON_Token{}

    source := parser.source
    at := parser.at

    for is_json_whitespace(source, at)
    {
        at += 1
    }

    if is_in_bounds(source, int(at))
    {
        result.type = .Token_Error
        result.value.count = 1
        result.value.data = source.data[at:]
        val := source.data[at]
        at += 1
        switch val
        {
        case '{': result.type = .Token_Open_Brace
        case '[': result.type = .Token_Open_Bracket
        case '}': result.type = .Token_Close_Brace
        case ']': result.type = .Token_Close_Bracket
        case ',': result.type = .Token_Comma
        case ':': result.type = .Token_Colon
        case ';': result.type = .Token_Semi_Colon

        case 'f':
            remain := "alse"
            keyword_remaining := Buffer{ len(remain), transmute([]u8)remain }
            parse_keyword(source, &at, keyword_remaining, .Token_False, &result)
        case 'n':
            remain := "ull"
            keyword_remaining := Buffer{ len(remain), transmute([]u8)remain }
            parse_keyword(source, &at, keyword_remaining, .Token_Null, &result)
        case 't':
            remain := "rue"
            keyword_remaining := Buffer{ len(remain), transmute([]u8)remain }
            parse_keyword(source, &at, keyword_remaining, .Token_True, &result)
        case '"':
            result.type = .Token_String_Literal
            string_start := at
            for is_in_bounds(source, int(at)) && source.data[at] != '"'
            {
                if is_in_bounds(source, int(at) + 1) &&
                   source.data[at] == '\\'           &&
                   source.data[at + 1] == '"'
                {
                    // NOTE(casey): Skip escaped quotation marks
                    at += 1
                }
                at += 1
            }
            result.value.data = source.data[string_start:]
            result.value.count = int(at - string_start)
            if is_in_bounds(source, int(at))
            {
                at += 1
            }
        case '-', '0'..='9':
            start := at - 1
            result.type = .Token_Number

            // NOTE(casey): Move past a leading negative sign if one exists
            if val == '-' && is_in_bounds(source, int(at))
            {
                val = source.data[at]
                at += 1
            }

            // NOTE(casey): If the leading digit wasn't 0, parse any digits 
            // before the decimal point
            if val != '0'
            {
                for is_json_digit(source, at)
                {
                    at += 1
                }
            }

            // NOTE(casey): If there is a decimal point, parse any digits after 
            // the decimal point
            if is_in_bounds(source, int(at)) && source.data[at] == '.'
            {
                at += 1
                for is_json_digit(source, at)
                {
                    at += 1
                }
            }

            // NOTE(casey): If it's in scientific notation, parse any digits 
            // after the "e"
            if is_in_bounds(source, int(at)) && 
               (source.data[at] == 'e' || source.data[at] == 'E')
            {
                at += 1
                if is_in_bounds(source, int(at)) &&
                   (source.data[at] == '+' || source.data[at] == '-')
                {
                    at += 1
                }
                for is_json_digit(source, at)
                {
                    at += 1
                }
            }

            result.value.count = int(at - start)
        case:
        }
    }

    parser.at = at

    return result
}

parse_json_list :: proc(
    allocator     :  mem.Allocator,
    parser        : ^JSON_Parser, 
    starting_token:  JSON_Token,
    end_type      :  JSON_Token_Type,
    has_labels    :  bool,
) -> ^JSON_Element
{
    // Casey might get this part wrong. Assigning stack allocated JSON_Element 
    // value like how Casey did in C++ w
    first_element: ^JSON_Element = nil
    last_element : ^JSON_Element = nil

    for is_parsing(parser)
    {
        label := Buffer{}
        value := get_json_token(parser)

        if has_labels
        {
            if value.type == .Token_String_Literal
            {
                label = value.value

                colon := get_json_token(parser)
                if colon.type == .Token_Colon
                {
                    value = get_json_token(parser)
                }
                else
                {
                    error(parser, colon, "Expected colon after field name")
                }
            }
            else if value.type != end_type
            {
                error(parser, value, "unexpected token in JSON")
            }
        }

        element := parse_json_element(allocator, parser, label, value)
        if element != nil
        {
            if last_element != nil
            {
                last_element.next_sibling = element
            }
            else
            {
                first_element = element
            }
            last_element = element
        }
        else if value.type == end_type
        {
            break
        }
        else
        {
            error(parser, value, "Unexpected token in JSON")
        }

        comma := get_json_token(parser)
        if comma.type == end_type
        {
            break
        }
        else if comma.type != .Token_Comma
        {
            error(parser, comma, "Unexpected token in JSON")
        }
    }

    return first_element
}

parse_json_element :: proc(
    allocator:  mem.Allocator,
    parser   : ^JSON_Parser,
    label    :  Buffer,
    value    :  JSON_Token,
) -> ^JSON_Element
{
    valid := true

    sub_element: ^JSON_Element = nil
    if value.type == .Token_Open_Bracket
    {
        sub_element = parse_json_list(
            allocator,
            parser,
            value,
            .Token_Close_Bracket, false,
        )
    }
    else if value.type == .Token_Open_Brace
    {
        sub_element = parse_json_list(
            allocator,
            parser,
            value,
            .Token_Close_Brace,
            true,
        )
    }
    else if value.type == .Token_String_Literal ||
            value.type == .Token_True           ||
            value.type == .Token_False          ||
            value.type == .Token_Null           ||
            value.type == .Token_Number
    {
        // NOTE(casey): Nothing to do here, since there is no additional data
    }
    else
    {
        valid = false
    }

    result: ^JSON_Element = nil

    if valid
    {
        result = new(JSON_Element, allocator)
        result.label = label
        result.value = value.value
        result.first_sub_element = sub_element
        result.next_sibling = nil
    }

    return result
}

parse_json :: proc(
    allocator : mem.Allocator,
    input_json: Buffer,
) -> ^JSON_Element
{
    parser := JSON_Parser{}
    parser.source = input_json
    
    return parse_json_element(
        allocator,
        &parser,
        Buffer{},
        get_json_token(&parser),
    )
}

free_json :: proc(allocator: mem.Allocator, element: ^JSON_Element)
{
    mut_element := element
    for mut_element != nil
    {
        free_element := mut_element
        mut_element = mut_element.next_sibling

        free_json(allocator, free_element.first_sub_element)
        free(free_element, allocator)
    }
}

lookup_element :: proc(object: ^JSON_Element, element_name: Buffer) -> ^JSON_Element
{
    result: ^JSON_Element = nil
    if object != nil
    {
        for search: ^JSON_Element = object.first_sub_element;
            search != nil;
            search = search.next_sibling
        {
            if are_equal(search.label, element_name)
            {
                result = search
                break
            }
        }
    }
    return result
}

convert_json_sign :: proc(source: Buffer, at_result: ^u64) -> f64
{
    at := at_result^

    result: f64 = 1.0
    if is_in_bounds(source, int(at)) && source.data[at] == '-'
    {
        result = -1.0
        at += 1
    }

    at_result^ = at

    return result
}

convert_json_number :: proc(source: Buffer, at_result: ^u64) -> f64
{
    at := at_result^

    result: f64 = 0.0
    for is_in_bounds(source, int(at))
    {
        char := source.data[at] - '0'
        if char < 10
        {
            result = 10.0 * result + f64(char)
            at += 1
        }
        else
        {
            break
        }
    }

    at_result^ = at

    return result
}

convert_element_to_f64 :: proc(object: ^JSON_Element, element_name: Buffer) -> f64
{
    result: f64 = 0.0

    element: ^JSON_Element = lookup_element(object, element_name)
    if element != nil
    {
        source := element.value
        at: u64 = 0

        sign := convert_json_sign(source, &at)
        number := convert_json_number(source, &at)

        if is_in_bounds(source, int(at)) && source.data[at] == '.'
        {
            at += 1
            C: f64 = 1.0 / 10.0
            for is_in_bounds(source, int(at))
            {
                char := source.data[at] - '0'
                if char < 10
                {
                    number = number + C * f64(char)
                    C *= 1.0 / 10.0
                    at += 1
                }
                else
                {
                    break
                }
            }
        }

        if is_in_bounds(source, int(at)) && 
           (source.data[at] == 'e' || source.data[at] =='E')
        {

            at += 1
            if is_in_bounds(source, int(at)) && source.data[at] == '+'
            {
                at += 1
            }

            exponent_sign := convert_json_sign(source, &at)
            exponent := exponent_sign * convert_json_number(source, &at)

            number *= math.pow(10.0, exponent)
        }

        result = sign * number
    }
    
    return result
}

parse_haversine_pairs :: proc(
    allocator     :           mem.Allocator = context.allocator,
    input_json    :           Buffer,
    max_pair_count:           u64, 
    pairs         : ^[dynamic]Haversine_Pair,
) -> u64
{
    pair_count: u64 = 0

    JSON := parse_json(allocator, input_json)

    name := "pairs"
    element_name := Buffer{ len(name), transmute([]u8)name }
    pairs_array := lookup_element(JSON, element_name)
    if pairs_array != nil
    {
        for element: ^JSON_Element = pairs_array.first_sub_element;
            element != nil && pair_count < max_pair_count;
            element = element.next_sibling
        {
            pair_count += 1

            x0_str := "x0"
            y0_str := "y0"
            x1_str := "x1"
            y1_str := "y1"

            x0 := convert_element_to_f64(
                element, 
                Buffer{ len(x0_str), transmute([]u8) x0_str },
            )
            y0 := convert_element_to_f64(
                element, 
                Buffer{ len(y0_str), transmute([]u8) y0_str },
            )
            x1 := convert_element_to_f64(
                element, 
                Buffer{ len(x1_str), transmute([]u8) x1_str },
            )
            y1 := convert_element_to_f64(
                element, 
                Buffer{ len(y1_str), transmute([]u8) y1_str },
            )

            append(pairs, Haversine_Pair{ x0 = x0, y0 = y0, x1 = x1, y1 = y1 })
        }
    }

    free_json(allocator, JSON)

    return pair_count
}
