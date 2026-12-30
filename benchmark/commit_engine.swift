// Headless commit-path probe: measure isolated FFI calls with a configurable idle gap.
// Build: swiftc -O -I crates/ime-ffi/include benchmark/commit_engine.swift target/release/libime_ffi.a -o benchmark/out/commit_engine
import Foundation
import ime

func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
func written() -> UInt64 {
    var info = rusage_info_current()
    let rc = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_CURRENT, $0)
        }
    }
    guard rc == 0 else { exit(7) }
    return info.ri_diskio_byteswritten
}
let args = CommandLine.arguments
guard args.count == 5, ime_config_init(args[1]) == IME_OK else { exit(2) }
let data = args[2], gapMs = UInt64(args[3])!, count = Int(args[4])!
let interval = useconds_t(gapMs * 1000)
guard let session = ime_session_new_with_data(
    data + "/wubi86-core.tsv", data + "/pinyin-chars.tsv", data + "/pinyin-core.tsv"),
    ime_session_batch_learning(session) == IME_OK,
    ime_session_configure(session) == IME_OK,
    ime_session_set_page_size(session, 7) == IME_OK else { exit(3) }
var letters: [Double] = [], spaces: [Double] = []
let initialBytes = written()
let sequence = Array("gfdsahjklmtrqyuiopnbvcx".utf8)
for index in 0..<count {
    let char = sequence[index % sequence.count]
    if gapMs > 0 { usleep(interval) }
    var start = now()
    guard ime_session_key(session, UInt32(char)) == IME_KEY_CONSUMED else { exit(4) }
    letters.append(Double(now() - start) / 1e6)
    if gapMs > 0 { usleep(interval) }
    start = now()
    guard ime_session_key(session, 32) == IME_KEY_COMMITTED else { exit(5) }
    spaces.append(Double(now() - start) / 1e6)
    let value = ime_session_commit(session)
    ime_string_free(value)
}
guard ime_session_flush_learning(session) == IME_OK else { exit(6) }
ime_session_free(session)
func summary(_ values: [Double]) -> [String: Any] {
    let sorted = values.sorted()
    func p(_ fraction: Double) -> Double { (sorted[Int(Double(sorted.count - 1) * fraction)] * 1000).rounded() / 1000 }
    return ["median_ms": p(0.5), "p95_ms": p(0.95), "max_ms": p(1)]
}
let result: [String: Any] = ["gap_ms": gapMs, "pairs": count, "disk_bytes_written": written() - initialBytes,
    "letter": summary(letters), "space": summary(spaces)]
let json = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
print(String(decoding: json, as: UTF8.self))
