import os
from pathlib import Path
import re
import stat
import sys

from grammars import load_language
from tree_sitter import Parser


TRIVIA = rb"(?:[ \t\r\n\v\f]++|//[^\r\n]*+)*+"
WORKSPACE_HEADER = re.compile(
    rb"(?:\xef\xbb\xbf)?(?:\#![^\r\n]*+)?+" + TRIVIA
    + rb"(?:\." + TRIVIA + rb")?Workspace" + TRIVIA + rb"\{"
)
STRING_ESCAPE = re.compile(r"\\(?:x[0-9a-fA-F]{2}|u\{[0-9a-fA-F]+\}|.)|\$\$")
ESCAPES = {"\\n": "\n", "\\r": "\r", "\\t": "\t", '\\"': '"', "\\'": "'", "\\\\": "\\", "$$": "$"}
MAX_MANIFEST_SIZE = 16 * 1024 * 1024


def manifest_bytes(path):
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as file:
        if not stat.S_ISREG(os.fstat(file.fileno()).st_mode):
            raise ValueError("workspace is not a regular file")
        data = file.read(MAX_MANIFEST_SIZE + 1)
        if len(data) > MAX_MANIFEST_SIZE:
            raise ValueError("workspace is too large")
        data.decode("utf-8")
        return data


def children(node):
    return [child for child in node.named_children if not child.is_extra]


def unescape(match):
    escape = match.group()
    if escape.startswith("\\x"):
        return chr(int(escape[2:], 16))
    if escape.startswith("\\u{"):
        return chr(int(escape[3:-1], 16))
    return ESCAPES[escape]


def ungroup(node):
    while node is not None and node.type == "primary":
        (value,) = children(node)
        if value.type != "tuple_expr":
            return value
        if any(child.type == "," for child in value.children):
            break
        (node,) = children(value)
    raise ValueError("expected a workspace list or string literal")


def strings(node):
    items = ungroup(node)
    if items.type != "list_expr":
        raise ValueError("expected a workspace list")
    values = []
    for item in children(items):
        literal = ungroup(item)
        text = literal.text.decode("utf-8")
        if literal.type == "raw_string":
            values.append(text[text.index('"') + 1 : text.rindex('"')])
        elif literal.type == "string" and not any(
            child.type.startswith("interpolation_") for child in children(literal)
        ):
            values.append(STRING_ESCAPE.sub(unescape, text[1:-1]))
        else:
            raise ValueError("expected a literal workspace path")
    return values


def segments(path):
    parts = path.split("/")
    if (
        path.startswith("/") or "//" in path or "\\" in path or "\0" in path
        or ".." in parts or re.match(r"^[A-Za-z]:", path)
    ):
        return None
    return tuple(part for part in parts if part and part != ".")


def same_directory(workspace, declared, actual):
    if declared == actual:
        return True
    directory = workspace
    for part in declared:
        directory /= part
        if directory.is_symlink():
            return False
    try:
        return directory.samefile(workspace.joinpath(*actual))
    except OSError:
        return False


def covers(workspace, member, relative):
    parts = segments(member)
    if not parts:
        return False
    if member != "**" and not member.endswith(("/*", "/**")):
        return len(parts) == len(relative) and same_directory(workspace, parts, relative)
    parent, leaf = parts[:-1], relative[len(parts) - 1 :]
    return (
        bool(leaf)
        and (parts[-1] == "**" or len(leaf) == 1)
        and not any(part.startswith(".") for part in leaf)
        and same_directory(workspace, parent, relative[: len(parent)])
    )


def membership(grammar, workspace, package):
    source = manifest_bytes(workspace)
    header = WORKSPACE_HEADER.match(source)
    if not header or b"\0" in source:
        return "source"
    if not package:
        return "workspace"
    parser = Parser(load_language(grammar, "blood"))
    root = parser.parse(b"Workspace {" + source[header.end() :]).root_node
    (manifest,) = children(root)
    if root.has_error or manifest.type != "manifest_item":
        return "workspace"
    fields = {}
    for field in children(manifest):
        name = field.child_by_field_name("name").text.removeprefix(b"r#")
        if name in fields or name not in {b"members", b"default", b"grants", b"toolchain"}:
            return "workspace"
        fields[name] = field.child_by_field_name("value")
    members = strings(fields[b"members"])

    def is_member(path):
        relative = segments(path)
        return relative and relative[0].lower().rstrip(". ") != ".blood" and any(
            covers(workspace.parent, member, relative) for member in members
        )

    if b"default" in fields and not all(is_member(entry) for entry in strings(fields[b"default"])):
        return "workspace"
    return "workspace" if is_member(package) else "standalone"


if __name__ == "__main__":
    _, grammar, manifest, package = sys.argv
    try:
        print(membership(Path(grammar), Path(manifest), package))
    except (AttributeError, KeyError, OSError, ValueError):
        print("workspace")
