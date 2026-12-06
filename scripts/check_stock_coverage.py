#!/usr/bin/env python3
"""Fail when packaged stock-normal modules are lost by profile-union staging."""
from pathlib import Path
import sys


def module_name(value: str) -> str:
    name = Path(value.strip()).name
    if name and not name.endswith(".ko"):
        name += ".ko"
    return name


def key(name: str) -> str:
    return name.removesuffix(".ko").replace("-", "_")


def names_in(path: Path) -> set[str]:
    result = set()
    for line in path.read_text().splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            result.add(module_name(line))
    return result


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit(f"Usage: {sys.argv[0]} BUILDER_ROOT STOCK_NORMAL_MANIFEST")
    builder = Path(sys.argv[1]).resolve()
    stock_path = Path(sys.argv[2]).resolve()
    aliases = {}
    for line in (builder / "config/module-aliases.txt").read_text().splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            old, new = line.split()
            aliases[module_name(old)] = module_name(new)

    stock = {aliases.get(name, name) for name in names_in(stock_path)}
    normal = names_in(builder / "out/symbol-check/modules.load.normal")
    normal_keys = {key(name) for name in normal}
    packaging = builder / "out/packaging"
    boot = {path.name for path in (packaging / "vendor_boot/lib/modules").glob("*.ko")}
    dlkm = {path.name for path in (packaging / "vendor_dlkm/lib/modules").glob("*.ko")}
    boot_keys = {key(name) for name in boot}
    dlkm_keys = {key(name) for name in dlkm}

    missing = []
    deferred = 0
    for name in sorted(stock, key=key):
        normalized = key(name)
        if normalized in normal_keys or normalized in dlkm_keys:
            deferred += normalized in dlkm_keys and normalized not in normal_keys
        elif normalized in boot_keys:
            missing.append(name)

    if missing:
        print("Stock-normal modules removed from both normal load and vendor_dlkm:", file=sys.stderr)
        for name in missing:
            print(f"  {name}", file=sys.stderr)
        raise SystemExit(1)
    print(f"Stock-normal coverage passed: {len(stock)} stock entries checked; "
          f"{deferred} deferred modules remain in vendor_dlkm")


if __name__ == "__main__":
    main()
