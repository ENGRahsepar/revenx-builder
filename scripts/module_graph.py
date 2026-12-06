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


def write_dependencies(path: str, dependencies: dict[str, set[str]]) -> None:
    with open(path, "w", encoding="utf-8") as dep_file:
        for module, providers in dependencies.items():
            suffix = " " + " ".join(sorted(providers)) if providers else ""
            dep_file.write(f"{module}:{suffix}\n")


def resolve_manifest(module_dir: str, seed_path: str, alias_path: str) -> set[str]:
    aliases = {}
    with open(alias_path, encoding="utf-8") as alias_file:
        for line in alias_file:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            old, new = line.split()
            aliases[module_name(old)] = module_name(new)

    directory = Path(module_dir)
    available = {path.name for path in directory.glob("*.ko")}
    resolved = set()
    missing = []
    for seed in sorted(read_manifest(seed_path)):
        module = aliases.get(seed, seed)
        if module not in available:
            resolution = f"{seed} -> {module}" if module != seed else seed
            missing.append(resolution)
            continue
        if module != seed:
            print(f"Resolved xaga module alias: {seed} -> {module}", file=sys.stderr)
        resolved.add(module)
    if missing:
        raise ValueError(
            "Required xaga seed(s) unavailable: " + ", ".join(missing))
    return resolved


def main() -> None:
    commands = ("augment", "closure", "order", "resolve", "shared-providers")
    if len(sys.argv) < 3 or sys.argv[1] not in commands:
        raise SystemExit(
            f"Usage: {sys.argv[0]} resolve <module dir> <seed> <aliases> | "
            f"augment <modules.dep> <extra dependencies> | "
            f"closure <modules.dep> <seed manifest> | "
            f"order <modules.dep> [selected manifest] | "
            f"shared-providers <modules.dep> <first-stage> <second-stage>"
        )

    command = sys.argv[1]
    if command == "resolve":
        if len(sys.argv) != 5:
            raise SystemExit("resolve requires a module directory, seed and alias file")
        print("\n".join(sorted(resolve_manifest(*sys.argv[2:5]))))
        return

    dependencies = read_dependencies(sys.argv[2])
    if command == "augment":
        if len(sys.argv) != 4:
            raise SystemExit("augment requires an extra-dependency file")
        extras = read_dependencies(sys.argv[3])
        for module, providers in extras.items():
            if module in dependencies:
                dependencies[module].update(providers & dependencies.keys())
        write_dependencies(sys.argv[2], dependencies)
        return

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
