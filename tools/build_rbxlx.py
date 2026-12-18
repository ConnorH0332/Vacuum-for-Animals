#!/usr/bin/env python3
"""Build a .rbxlx place from default.project.json (minimal Rojo subset).

Maps folders to Folder instances and *.luau files to scripts:
  X.server.luau -> Script, X.client.luau -> LocalScript, X.luau -> ModuleScript.
Usage: python3 tools/build_rbxlx.py out.rbxlx
"""
import json
import os
import sys
from xml.sax.saxutils import escape

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ref_counter = [0]
SERVICES = {"ReplicatedStorage", "ServerScriptService", "StarterPlayer", "StarterPlayerScripts",
            "StarterCharacterScripts", "Workspace", "ServerStorage", "StarterGui", "Lighting", "SoundService"}


def ref():
    ref_counter[0] += 1
    return "RBX%08X" % ref_counter[0]


def cdata(src):
    return "<![CDATA[" + src.replace("]]>", "]]]]><![CDATA[>") + "]]>"


def script_item(name, cls, src):
    return (
        f'<Item class="{cls}" referent="{ref()}"><Properties>'
        f'<string name="Name">{escape(name)}</string>'
        f'<ProtectedString name="Source">{cdata(src)}</ProtectedString>'
        f"</Properties></Item>"
    )


def fs_item(path, name=None):
    base = os.path.basename(path)
    if os.path.isdir(path):
        nm = name or base
        children = "".join(fs_item(os.path.join(path, c)) for c in sorted(os.listdir(path)))
        return (
            f'<Item class="Folder" referent="{ref()}"><Properties>'
            f'<string name="Name">{escape(nm)}</string></Properties>{children}</Item>'
        )
    if not base.endswith(".luau"):
        return ""
    with open(path, encoding="utf-8") as f:
        src = f.read()
    stem = base[: -len(".luau")]
    if stem.endswith(".server"):
        return script_item(name or stem[: -len(".server")], "Script", src)
    if stem.endswith(".client"):
        return script_item(name or stem[: -len(".client")], "LocalScript", src)
    return script_item(name or stem, "ModuleScript", src)


def tree_item(name, node):
    if "$path" in node:
        return fs_item(os.path.join(ROOT, node["$path"]), name)
    cls = node.get("$className") or (name if name in SERVICES else "Folder")
    children = "".join(tree_item(k, v) for k, v in node.items() if not k.startswith("$"))
    return (
        f'<Item class="{cls}" referent="{ref()}"><Properties>'
        f'<string name="Name">{escape(name)}</string></Properties>{children}</Item>'
    )


def main():
    with open(os.path.join(ROOT, "default.project.json"), encoding="utf-8") as f:
        project = json.load(f)
    body = "".join(tree_item(k, v) for k, v in project["tree"].items() if not k.startswith("$"))
    out = (
        '<roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" '
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" '
        'xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4">'
        + body
        + "</roblox>"
    )
    with open(sys.argv[1], "w", encoding="utf-8") as f:
        f.write(out)
    print("wrote", sys.argv[1], len(out), "bytes")


if __name__ == "__main__":
    main()
