#!/usr/bin/env python3
"""Create dependency-closed, topologically ordered kernel module manifests."""

from pathlib import Path
import sys


def module_name(value: str) -> str:
    name = Path(value.strip()).name
    if name and not name.endswith(".ko"):
        name += ".ko"
    return name


def read_manifest(path: str) -> set[str]:
    modules = set()
    with open(path, encoding="utf-8") as manifest:
        for line in manifest:
            line = line.strip()
            if line and not line.startswith("#"):
                modules.add(module_name(line))
    return modules


def read_dependencies(path: str) -> dict[str, set[str]]:
    dependencies = {}
    with open(path, encoding="utf-8") as dep_file:
        for line in dep_file:
            if ":" not in line:
                continue
            module, rest = line.split(":", 1)
            name = module_name(module)
            dependencies[name] = {
                module_name(item) for item in rest.split() if item.strip()
            }
    return dependencies


def dependency_closure(
    dependencies: dict[str, set[str]], seeds: set[str]
) -> set[str]:
    missing = sorted(seeds - dependencies.keys())
    if missing:
        raise ValueError(f"Modules absent from dependency graph: {', '.join(missing)}")

    selected = set()
    pending = sorted(seeds, reverse=True)
    while pending:
        module = pending.pop()
        if module in selected:
            continue
        selected.add(module)
        pending.extend(sorted(dependencies[module] - selected, reverse=True))
    return selected


def topological_order(
    dependencies: dict[str, set[str]], selected: set[str]
) -> list[str]:
    missing = sorted(selected - dependencies.keys())
    if missing:
        raise ValueError(f"Modules absent from dependency graph: {', '.join(missing)}")

    ordered = []
    remaining = set(selected)
    while remaining:
        ready = sorted(
            module
            for module in remaining
            if not (dependencies[module] & remaining)
        )
        if not ready:
            cycle = ", ".join(sorted(remaining))
            raise ValueError(f"Dependency cycle prevents ordering: {cycle}")
        ordered.extend(ready)
        remaining.difference_update(ready)
    return ordered


def main() -> None:
    commands = ("closure", "order", "shared-providers")
    if len(sys.argv) < 3 or sys.argv[1] not in commands:
        raise SystemExit(
            f"Usage: {sys.argv[0]} closure <modules.dep> <seed manifest> | "
            f"order <modules.dep> [selected manifest] | "
            f"shared-providers <modules.dep> <first-stage> <second-stage>"
        )

    command, dep_path = sys.argv[1:3]
    dependencies = read_dependencies(dep_path)
    if command == "closure":
        if len(sys.argv) != 4:
            raise SystemExit("closure requires exactly one seed manifest")
        selected = dependency_closure(dependencies, read_manifest(sys.argv[3]))
    elif command == "shared-providers":
        if len(sys.argv) != 5:
            raise SystemExit("shared-providers requires first- and second-stage manifests")
        first_stage = read_manifest(sys.argv[3])
        second_stage = read_manifest(sys.argv[4])
        selected = dependency_closure(dependencies, second_stage) & first_stage
    else:
        if len(sys.argv) not in (3, 4):
            raise SystemExit("order accepts zero or one selected manifest")
        selected = (
            read_manifest(sys.argv[3]) if len(sys.argv) == 4 else set(dependencies)
        )

    print("\n".join(topological_order(dependencies, selected)))


if __name__ == "__main__":
    try:
        main()
    except ValueError as error:
        raise SystemExit(f"module graph error: {error}") from error
