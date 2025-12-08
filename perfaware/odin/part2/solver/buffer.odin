package main

import "core:mem"

Buffer :: struct
{
    count:   int,
    data : []byte
}

is_in_bounds :: proc(source: Buffer, at: int) -> bool
{
    return at < source.count
}

are_equal :: proc(a: Buffer, b: Buffer) -> bool
{
    if a.count != b.count
    {
        return false
    }
    for index: int = 0; index < a.count; index += 1
    {
        if a.data[index] != b.data[index]
        {
            return false
        }
    }
    return true
}

allocate_buffer :: proc(allocator: mem.Allocator, count: int) -> (
    result: Buffer, err: mem.Allocator_Error,
)
{
    result.count = count
    result.data = make_slice([]u8, count, allocator) or_return
    
    return
}

free_buffer :: proc(allocator: mem.Allocator, buffer: ^Buffer)
{
    delete(buffer.data, allocator)
    buffer.count = 0
    buffer.data = nil
}
