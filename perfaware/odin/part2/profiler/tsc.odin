package profiler

import "base:intrinsics"
import "core:os"
import "core:flags"
import "core:fmt"
import "core:sys/linux"
import "core:sys/windows"
import "core:time"

Option :: struct
{
    wait_time: u64  `args:"pos=0" usage:"wait time (in milisecond) used for estimate TSC frequency"`,
    wsl      : bool `args:"pos=1" usage:"inform this executable is running in WSL"`
}

Get_OS_Timer_Freq_Error :: union
{
    linux.Errno,
    u32
}

Get_TSC_Freq_Error :: union
{
    Get_OS_Timer_Freq_Error
}

get_os_timer_freq :: proc() -> (u64, Get_OS_Timer_Freq_Error)
{
    when ODIN_OS == .Windows
    { // period of `QueryPerformanceCounter` is 10 us.
        out: windows.LARGE_INTEGER

        // Already converted to Hz
        if !windows.QueryPerformanceFrequency(&out)
        {
            return 0, windows.GetLastError()
        }

        return u64(out), nil
    }
    else
    { // period is usually 1 ns.
        // MONOTONIC_RAW means local oscilator
        res_spec, errno := linux.clock_getres(.MONOTONIC_RAW)
        if errno != .NONE
        {
            return 0, errno
        }

        s_in_ns := u64(time.duration_nanoseconds(time.Second))

        // convert to ns

        res := u64(res_spec.time_sec) * s_in_ns + u64(res_spec.time_nsec)

        // to Hz
        osc_freq := res * s_in_ns

        return osc_freq, nil
    }
}

get_os_timer_reading :: proc() -> (u64, Get_OS_Timer_Freq_Error)
{
    when ODIN_OS == .Windows
    {
        out: windows.LARGE_INTEGER

        if !windows.QueryPerformanceCounter(&out)
        {
            return 0, windows.GetLastError()
        }

        return u64(out), nil
    }
    else
    {
        res_spec, errno := linux.clock_gettime(.MONOTONIC_RAW)

        if errno != .NONE
        {
            return 0, errno
        }

        s_in_ns := u64(time.duration_nanoseconds(time.Second))

        res := u64(res_spec.time_sec) * s_in_ns + u64(res_spec.time_nsec)

        return res, nil
    }
}

get_tsc_reading :: proc() -> u64
{
    return u64(intrinsics.read_cycle_counter())
}

get_tsc_freq :: proc(wait_period: u64) -> (u64, u64, Get_TSC_Freq_Error)
{
    os_freq, err := get_os_timer_freq()
    if err != nil
    {
        return 0, 0, err
    }

    tsc_begin := get_tsc_reading()

    os_begin: u64
    os_begin, err = get_os_timer_reading()
    if err != nil
    {
        return 0, 0, err
    }

    os_elapse: u64 = 0

    for os_elapse < os_freq
    {
        os_end, err := get_os_timer_reading()
        if err != nil
        {
            return 0, 0, err
        }

        os_elapse = os_end - os_begin 
    }

    tsc_end := get_tsc_reading()

    return os_freq, (tsc_end - tsc_begin) * os_freq / os_elapse, nil
}

main :: proc()
{
    Option :: struct
    {
        wait_time: u64 `args:"pos=0" usage:"number of wait time measured in OS timer period. A period of an OS timer means the amount of time that OS timer will take to increment one step / one tick."`
    }

    opt: Option = {
        wait_time = 1
    }

    flags.parse_or_exit(&opt, os.args, .Unix)

    os_freq, tsc_freq, err := get_tsc_freq(opt.wait_time)
    if err != nil
    {
        fmt.fprintfln(os.stderr, "get_tsc_freq(): %d", err)
        return
    }
    fmt.printfln("OS timer frequency: %d Hz", os_freq)
    fmt.printfln("TSC frequency: %d Hz", tsc_freq)
}
