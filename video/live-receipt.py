"""Bind the selected, locally verified take to its installed host."""
import hashlib
import json
from pathlib import Path
import sys

take, product, host = sys.argv[1:]
receipt = {
    "product": product,
    "example": hashlib.sha256((Path(__file__).parent / "src/example.json").read_bytes()).hexdigest(),
    "host": hashlib.sha256(Path(host).read_bytes()).hexdigest(),
    "take": hashlib.sha256(Path(take).read_bytes()).hexdigest(),
}
if take.endswith("-GuideTake.mp4"):
    receipt["guide"] = hashlib.sha256((Path(__file__).parent / "src/guide.json").read_bytes()).hexdigest()
    receipt["times"] = hashlib.sha256(Path(take).with_suffix(".times.json").read_bytes()).hexdigest()
Path(take).with_suffix(".json").write_text(json.dumps(receipt, indent=2) + "\n")
