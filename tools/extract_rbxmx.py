#!/usr/bin/env python3
"""Extract one instance subtree from a Studio-saved .rbxlx into a standalone .rbxmx.

Used for the Blender creature templates: Studio's 3D importer uploads the
meshes and textures, a Studio command builds ReplicatedStorage.CreatureModels,
the scratch place is saved as XML, and this script copies that folder (with
the SharedStrings it references) into assets/.
Usage: python3 tools/extract_rbxmx.py place.rbxlx FolderName out.rbxmx
"""
import sys
import xml.etree.ElementTree as ET


def name_of(item):
    for c in item.find("Properties"):
        if c.get("name") == "Name":
            return c.text
    return None


def main():
    src, folder, out = sys.argv[1:4]
    root = ET.parse(src).getroot()
    target = None
    for it in root.iter("Item"):
        if name_of(it) == folder:
            target = it
            break
    if target is None:
        sys.exit(f"{folder} not found")
    used = set()
    for el in target.iter():
        if el.tag == "SharedString" and el.text:
            used.add(el.text.strip())
    shared = ET.Element("SharedStrings")
    ss = root.find("SharedStrings")
    if ss is not None:
        for s in ss:
            if s.get("md5") in used:
                shared.append(s)
    # drop per-session identity so rebuilt places don't duplicate ids
    for el in target.iter("Properties"):
        for c in list(el):
            if c.get("name") in ("UniqueId", "HistoryId"):
                el.remove(c)
    doc = ET.Element("roblox", {"version": "4"})
    doc.append(target)
    doc.append(shared)
    ET.ElementTree(doc).write(out, encoding="utf-8", xml_declaration=False)
    n = sum(1 for _ in target.iter("Item"))
    print(f"wrote {out}: {n} instances, {len(shared)} shared strings")


if __name__ == "__main__":
    main()
