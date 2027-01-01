"""Build the production practice window using the lifecycle test's source list."""
import runpy
import shutil
import subprocess
from pathlib import Path

here = Path(__file__).resolve().parent
root = here.parents[2]
tests = root / "platforms/macos/tests"
import sys
sys.path.insert(0, str(tests))
spec = runpy.run_path(str(tests / "test-practice-window-memory.py"))
sources = [root / ("modules/keymap/Sources" if n in spec["KEYMAP_SOURCES"]
                   else "platforms/macos/Sources") / n for n in spec["SOURCES"]]
original = root / "platforms/macos/Sources/PracticeWindow.swift"
instrumented = Path(original.name)
code = original.read_text()
for marker, trace in [
    ("NSAccessibility.post(element: NSApp", 'probeTrace("post")'),
    ("private func focusLessonCurrentControl() {", 'probeTrace("focus-before"); defer { probeTrace("focus-after") }'),
]:
    if code.count(marker) != 1:
        raise RuntimeError("旁白探针插入点已变化")
    if marker.endswith("{"):
        code = code.replace(marker, marker + "\n        " + trace)
    else:
        code = code.replace(marker, trace + "\n        " + marker)
instrumented.write_text(code)
sources[sources.index(original)] = instrumented
resources = Path("Resources")
resources.mkdir(exist_ok=True)
for path in ("data/lessons/first-lesson-v1.tsv", "data/lessons/course-v1.tsv",
             "data/generated/B0-runtime.tsv", "modules/keymap/data/key-roots-wubi86.tsv",
             "data/generated/wubi86-core.tsv", "data/sources/wubi86-level3-codes.tsv"):
    shutil.copy(root / path, resources)
shutil.copy(here / "Practice.swift", "main.swift")
subprocess.run(["cargo", "build", "--offline", "--release", "-p", "ime-ffi"], cwd=root, check=True)
subprocess.run(["swiftc", "-warnings-as-errors", "-I", root / "crates/ime-ffi/include",
                "main.swift", *sources, root / "target/release/libime_ffi.a",
                "-framework", "AppKit", "-o", "practice"], check=True)
