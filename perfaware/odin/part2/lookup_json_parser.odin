package main

import "core:mem"
import "core:log"

JSON_Token_Type :: enum
{
    TOKEN_END_OF_STREAM,
    TOKEN_ERROR,

    TOKEN_OPEN_BRACE,
    TOKEN_OPEN_BRACKET,
    TOKEN_CLOSE_BRACE,
    TOKEN_CLOSE_BRACKET,
    TOKEN_COMMA,
    TOKEN_COLON,
    TOKEN_SEMI_COLON,
    TOKEN_STRING_LITERAL,
    TOKEN_NUMBER,
    TOKEN_TRUE,
    TOKEN_FALSE,
    TOKEN_NULL,

    TOKEN_COUNT,
}

JSON_Token :: struct
{
    type:  JSON_Token_Type,
    value: Buffer
}

JSON_Element :: struct
{
    label:              Buffer,
    value:              Buffer,
    first_sub_element: ^JSON_Element,
    next_sibling:      ^JSON_Element
}

JSON_Parser :: struct
{
    source:    Buffer,
    at:        int,
    had_error: bool
}

is_json_digit :: proc(source: Buffer, at: int) -> (result: bool)
{
    result = false

    if !is_in_bounds(source, at)
    {
        return
    }

    val := source.data[at]
    result = (val >= '0') && (val <= '9')

    return
}

is_json_whitespace :: proc(source: Buffer, at: int) -> (result: bool)
{
    result = false

    if !is_in_bounds(source, at)
    {
        return
    }

    val := source.data[at]
    result = (val == ' ')  ||
             (val == '\t') ||
             (val == '\n') ||
             (val == '\r')
    return
}

is_parsing :: proc(parser: ^JSON_Parser) -> bool
{
    return !parser.had_error && is_in_bounds(parser.source, parser.at)
}

log_json_parser_error :: proc(
    parser: ^JSON_Parser, token: JSON_Token, msg: string,
)
{
    parser.had_error = true
    log.errorf("\"%s\" - %s\n", token.value, msg)
}

// Parse remaining part of a keyword token. The first character of a keyword 
// token is already marked after it's used to determine the type of a token.
//
// The pass in `at` is already set to position of the second character of a 
// keyword token.
// 
// parse_keyword is a subroutine, which means that it will advance underlying 
// value of `at` pointer
parse_keyword :: proc(
    source: Buffer,
    at: ^int,
    keyword_remaining: Buffer,
    type: JSON_Token_Type,
    result: ^JSON_Token
)
{
    if (source.count - at^) < keyword_remaining.count
    {
        return
    }

    check := source
    check.data = check.data[at^:]
    check.count = keyword_remaining.count
    if are_equal(check, keyword_remaining)
    {
        result.type = type
        result.value.count += keyword_remaining.count
        at^ += keyword_remaining.count
    }
}

get_json_token :: proc(parser: ^JSON_Parser) -> (result: JSON_Token)
{
    result = {}

    source := parser.source
    at := parser.at

    // skip whitespace until first character that is not a whitespace, aka, 
    // first character of a token
    for is_json_whitespace(source, at)
    {
        at += 1
    }

    if !is_in_bounds(source, at)
    {
        result.type = .TOKEN_END_OF_STREAM

        parser.at = at

        return
    }

    // read first character of a token 
    result.type = .TOKEN_ERROR
    result.value.count = 1
    result.value.data = source.data[at:] // slicing
    val := source.data[at]

    // move "at" ahead to reach to the second character of a token
    at += 1

    // val
    // |
    // v
    // token
    //  ^
    //  |
    //  at

    // use first character to determine the type of token
    switch val
    {
    case '{': result.type = .TOKEN_OPEN_BRACE
    case '[': result.type = .TOKEN_OPEN_BRACKET
    case '}': result.type = .TOKEN_CLOSE_BRACE
    case ']': result.type = .TOKEN_CLOSE_BRACKET
    case ',': result.type = .TOKEN_COMMA
    case ':': result.type = .TOKEN_COLON
    case ';': result.type = .TOKEN_SEMI_COLON

    case 'f': 
        keyword_remaining := "alse"
        parse_keyword(
            source,
            &at,
            {
                count = len(keyword_remaining),
                data = transmute([]byte) keyword_remaining,
            },
            .TOKEN_FALSE,
            &result,
        )
    case 'n':
        keyword_remaining := "ull"
        parse_keyword(
            source,
            &at,
            {
                count = len(keyword_remaining),
                data = transmute([]byte) keyword_remaining,
            },
            .TOKEN_NULL,
            &result,
        )
    case 't':
        keyword_remaining := "rue"
        parse_keyword(
            source,
            &at,
            {
                count = len(keyword_remaining),
                data = transmute([]byte) keyword_remaining,
            },
            .TOKEN_TRUE,
            &result,
        )
    case '"':
        result.type = .TOKEN_STRING_LITERAL

        // `at` is already advance to the next character after the first 
        // quotation of a string literal 
        string_start := at

        // read until the second quotation of a string literal
        for is_in_bounds(source, at) && source.data[at] != '"' {
            if is_in_bounds(source, at + 1) && 
               source.data[at] == '\\'      && 
               source.data[at + 1] == '"'
            {
                // original note from (casey): skip escaped quotation marks
                at += 1
            }

            at += 1
        }

        result.value.data = source.data[string_start:]
        result.value.count = at - string_start

        // need to advance "at" one more since we already mark the second qutation
        if is_in_bounds(source, at)
        {
            at += 1
        }
    case '-', '0'..='9':
        // since this token is a number, and first character is part of value 
        // of this token type, move 'at' back
        start := at - 1

        result.type = .TOKEN_NUMBER

        if val == '-' && is_in_bounds(source, at)
        {
            val = source.data[at]
            at += 1
        }

        // original note from casey: if the leading digit isn't 0, parse any 
        // digits before the decimal point
        if val != '0'
        {
            for is_json_digit(source, at)
            {
                at += 1
            }
        }

        // original note from casey: if there is a decimal point, 
        // parse any digits after decimal point
        if is_in_bounds(source, at) && source.data[at] == '.'
        {
            // since decimal point is already marked, move `at` forward
            at += 1
            for is_json_digit(source, at)
            {
                at += 1
            }
        }

        // original note from casey: if it is in scientific notation, parse any 
        // digits after the "e"
        if is_in_bounds(source, at) && 
           (source.data[at] == 'e' || source.data[at] == 'E')
        {
            // since 'e' and 'E' is already marked, move `at` forward
            at += 1

            if is_in_bounds(source, at) && 
               (source.data[at] == '+' || source.data[at] == '-')
            {
                // since '+' or '-' is already marked, move `at` forward
                at += 1
            }

            for is_json_digit(source, at)
            {
                at += 1
            }
        }

        result.value.count = at - start
    }

    parser.at = at

    return
}

parse_json_element :: proc(
    allocator: mem.Allocator,
    parser: ^JSON_Parser,
    label: Buffer,
    value: JSON_Token,
) -> (result: ^JSON_Element, err: mem.Allocator_Error)
{
    valid := true

    sub_element: ^JSON_Element = nil

    if value.type == .TOKEN_OPEN_BRACKET
    {
    }
    else if value.type == .TOKEN_OPEN_BRACE
    {
    }
    else if value.type == .TOKEN_STRING_LITERAL ||
            value.type == .TOKEN_TRUE           ||
            value.type == .TOKEN_FALSE          ||
            value.type == .TOKEN_NUMBER
    {
        // original note from casey: nothing to do here, since there is no 
        // additional data
    }
    else
    {
        valid = false
    }

    result = nil

    if !valid
    {
        return
    }

    result = new(JSON_Element, allocator) or_return
    result.label = label
    result.value = value.value
    result.first_sub_element = sub_element
    result.next_sibling = nil

    return
}

parse_json_list :: proc(
    allocator: mem.Allocator,
    parser: ^JSON_Parser,
    starting_token: JSON_Token,
    end_type: JSON_Token_Type,
    has_labels: bool,
) -> (result: ^JSON_Element, err: mem.Allocator_Error)
{
    first_element: ^JSON_Element = &{}
    last_element: ^JSON_Element = &{}

    for is_parsing(parser)
    {
        label: Buffer = {}
        value := get_json_token(parser)

        if has_labels
        {
            if value.type == .TOKEN_STRING_LITERAL
            {
                label = value.value

                colon := get_json_token(parser)
                if colon.type == .TOKEN_COLON
                {
                    value = get_json_token(parser)
                }
                else
                {
                    log_json_parser_error(parser, colon, "Expected colon after field name")
                }
            }
            else if value.type != end_type
            {
                log_json_parser_error(parser, value, "Unexpected token in JSON")
            }
        }

        element := parse_json_element(allocator, parser, label, value) or_return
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
            log_json_parser_error(parser, value, "Unexpected token in JSON")
        }

        comma := get_json_token(parser)
        if comma.type == end_type
        {
            break
        }
        else if comma.type != .TOKEN_COMMA
        {
            log_json_parser_error(parser, comma, "Unexpected token in JSON")
        }
    }

    result = first_element

    return
}

parse_json :: proc(allocator: mem.Allocator, input_json: Buffer) -> (
    ^JSON_Element, mem.Allocator_Error,
)
{
    parser: JSON_Parser = {}
    parser.source = input_json
    return parse_json_element(allocator, &parser, {}, get_json_token(&parser))
}

free_json :: proc(allocator: mem.Allocator, element: ^JSON_Element) -> (
    err: mem.Allocator_Error,
)
{
    element := element

    for element != nil
    {
        free_element: ^JSON_Element = element
        element = element.next_sibling

        free_json(allocator, free_element.first_sub_element) or_return
        free(free_element, allocator) or_return
    }

    return
}

look_up_element :: proc(object: ^JSON_Element, element_name: Buffer) -> (
    result: ^JSON_Element,
)
{
    result = nil

    if object == nil
    {
        return
    }

    for 
        search: ^JSON_Element = object.first_sub_element;
        search != nil; 
        search = search.next_sibling
    {
        if are_equal(search.label, element_name)
        {
            result = search
            break
        }
    }

    return
}

convert_json_sign :: proc(source: Buffer, at_result: ^u64) -> (result: f64)
{
    at: u64 = at_result^

    result = 1.0

    if is_in_bounds(source, cast(int) at) && source.data[at] == '-'
    {
        result = -1.0
        at += 1
    }

    at_result^ += 1

    return
}

convert_json_number :: proc(source: Buffer, at_result: ^u64) -> (result: f64)
{
    at := at_result^

    result = 0.0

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

    return
}

convert_element_to_f64 :: proc(object: ^JSON_Element, element_name: Buffer) -> (
    result: f64,
)
{
    result = 0.0

    element: ^JSON_Element = look_up_element(object, element_name)

    if element == nil
    {
        return
    }

    source := element.value
    at: u64 = 0
    
    sign := convert_json_sign(source, &at)
    number := convert_json_number(source, &at)

    if is_in_bounds(source, int(at)) && source.data[at] == '.'
    {
        at += 1

        c := 1.0 / 10.0

        for is_in_bounds(source, int(at))
        {
            char := source.data[at] - '0'
            if char < 10
            {
                number = number + c * f64(char)
                c *= 1.0 / 10.0
                at += 1
            }
            else
            {
                break
            }
        }
    }

    if is_in_bounds(source, int(at)) && (source.data[at] == 'e' || source.data[at] == 'e')
    {
        at += 1
        if is_in_bounds(source, int(at)) && source.data[at] == '+'
        {
            at += 1
        }

        exponent_sign := convert_json_sign(source, &at)
        exponent := exponent_sign * convert_json_number(source, &at)

        number *= pow(10.0, exponent)
    }

    result = sign * number

    return
}

parse_haversine_pairs :: proc(
    allocator: mem.Allocator,
    input_json: Buffer,
    max_pair_count: u64,
    haversine_pair: []Haversine_Pair,
) -> (result: u64, err: mem.Allocator_Error)
{
    pair_count: u64 = 0

    JSON: ^JSON_Element = parse_json(allocator, input_json) or_return

    pairs_array: ^JSON_Element = look_up_element(
        JSON,
        Buffer{
            count = 5,
            data = []byte{ 'p', 'a', 'i', 'r', 's' },
        },
    )

    if pairs_array != nil
    {
        for 
            element := pairs_array.first_sub_element;
            element != nil && pair_count < max_pair_count;
            element = element.next_sibling
        {
            pair := haversine_pair[pair_count]
            pair_count += 1

            pair.x0 = convert_element_to_f64(element, Buffer{ count = 2, data = []byte{ 'x', '0' } })
            pair.y0 = convert_element_to_f64(element, Buffer{ count = 2, data = []byte{ 'y', '0' } })
            pair.x1 = convert_element_to_f64(element, Buffer{ count = 2, data = []byte{ 'x', '1' } })
            pair.x1 = convert_element_to_f64(element, Buffer{ count = 2, data = []byte{ 'y', '1' } })
        }
    }

    free_json(allocator, JSON) or_return

    result = pair_count

    return
}
