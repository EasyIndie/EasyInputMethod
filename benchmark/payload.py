"""Inspect already expanded installers, without opening apps or running scripts."""
import argparse
import json
from pathlib import Path
from suite import bundle, PRODUCTS

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    result = {}
    for key, product in PRODUCTS.items():
        if product.get("system"):
            continue
        apps = [p for p in args.directory.rglob(product["app"]) if not p.is_symlink()]
        if len(apps) > 1:
            parser.error(f"{key} 存在多个包")
        if apps:
            result[key] = bundle(apps[0])
    if not result:
        parser.error("未发现应用包")
    print(json.dumps(result, indent=2, ensure_ascii=False))
