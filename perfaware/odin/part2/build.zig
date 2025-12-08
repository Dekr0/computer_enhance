const BuildError = error
{
    MissingGenerateArg,
    NotEnoughGenerateArgs,
};

pub fn build(b: *std.Build) void
{
    const gen_step = b.step("gen", "generate haversine distance inputs");
    gen_step.makeFn = genStep;
}

pub fn genStep(s: *std.Build.Step, _: std.Build.Step.MakeOptions) anyerror!void
{
    if (s.owner.args) |safe_args|
    {
        if (safe_args.len <= 0)
        {
            return BuildError.MissingGenerateArg;
        }

        if (safe_args.len != 3)
        {
            return BuildError.NotEnoughGenerateArgs;
        }

        var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
        const allocator = arena.allocator();
        defer arena.deinit();
        const cmds = &.{
            "odin",
            "run",
            "./gen",
            safe_args[0],
            safe_args[1],
            safe_args[2],
        };
        const res = try std.process.Child.run(.{
            .allocator = allocator,
            .argv = cmds,
        });
        if (res.term.Exited != 0)
        {
            const argvs = try std.mem.join(allocator, " ", cmds);
            std.log.err("{s}: {s}", .{ argvs, res.stderr });
        }
    }
    else
    {
        return BuildError.MissingGenerateArg; 
    }
}

const std = @import("std");
