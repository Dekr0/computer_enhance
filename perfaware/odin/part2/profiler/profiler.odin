package profiler

import "core:mem"

Block :: struct
{
    hit_count   : u64,
    total_elapse: u64,
    min_elapse  : u64,
    max_elapse  : u64
}

Block_Profiler_Ctx :: struct
{
    block_arena  : mem.Allocator,
    block_map_gpa: mem.Allocator,
    block_map    : map[string]^Block
}

block_profiler_ctx_init :: proc(
    block_arena  : mem.Allocator,
    block_map_gpa: mem.Allocator = context.allocator
) -> (
    b: Block_Profiler_Ctx,
)
{
    b.block_arena = block_arena
}
