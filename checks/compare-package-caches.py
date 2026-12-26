from pathlib import Path
import stat
import sys


def entries(root: Path, prefix: Path = Path(".")) -> dict[Path, object]:
    result: dict[Path, object] = {}
    for file in (root / prefix).iterdir():
        relative = file.relative_to(root)
        if relative in {Path("git"), Path("ffi-symbols")}:
            continue
        mode = file.lstat().st_mode
        if stat.S_ISDIR(mode):
            result[relative] = ("directory",)
            result.update(entries(root, relative))
        elif stat.S_ISLNK(mode):
            result[relative] = ("symlink", file.readlink())
        elif stat.S_ISREG(mode):
            result[relative] = ("file", bool(mode & stat.S_IXUSR), file.read_bytes())
        else:
            raise ValueError(f"unexpected entry {file}")
    return result


def main(left: Path, right: Path) -> int:
    reference, mirror = entries(left), entries(right)
    different = sorted(path for path in reference.keys() | mirror.keys() if reference.get(path) != mirror.get(path))
    for path in different:
        print(f"cache entry differs: {path}", file=sys.stderr)
    return int(bool(different))


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1]), Path(sys.argv[2])))
