// One-shot process accounting probe for endurance batches (no root, no task suspension).
// Build: swiftc -O -warnings-as-errors benchmark/rusage.swift -o benchmark/out/rusage
import Darwin
import Foundation

guard CommandLine.arguments.count == 2, let pid = pid_t(CommandLine.arguments[1]) else { exit(2) }
var info = rusage_info_current()
let rc = withUnsafeMutablePointer(to: &info) { pointer -> Int32 in
    pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in
        proc_pid_rusage(pid, RUSAGE_INFO_CURRENT, rebound)
    }
}
guard rc == 0 else { exit(3) }
var timebase = mach_timebase_info_data_t()
guard mach_timebase_info(&timebase) == KERN_SUCCESS, timebase.denom != 0 else { exit(4) }
func nanoseconds(_ ticks: UInt64) -> UInt64 {
    UInt64((Double(ticks) * Double(timebase.numer) / Double(timebase.denom)).rounded())
}
let result: [String: Any] = [
    "user_ns": nanoseconds(info.ri_user_time),
    "system_ns": nanoseconds(info.ri_system_time),
    "energy_nj": info.ri_energy_nj,
    "idle_wakeups": info.ri_pkg_idle_wkups,
    "interrupt_wakeups": info.ri_interrupt_wkups,
    "disk_bytes_read": info.ri_diskio_bytesread,
    "disk_bytes_written": info.ri_diskio_byteswritten,
    "footprint_bytes": info.ri_phys_footprint,
    "cycles": info.ri_cycles,
    "instructions": info.ri_instructions,
]
let data = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
print(String(decoding: data, as: UTF8.self))
