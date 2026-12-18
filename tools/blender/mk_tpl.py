import json, sys
ENV = {"cottonbun": (2.2, 2.8, 2.5), "pebblechick": (2.0, 2.3, 2.0), "woolbleat": (3.0, 2.8, 3.6), "amberfox": (2.6, 3.0, 4.6),
       "clovercalf": (3.8, 3.8, 4.5), "reedbill": (2.3, 2.5, 2.7), "shellotter": (2.6, 2.7, 3.8), "lilypadleap": (2.9, 2.7, 2.9),
       "glowfin": (2.6, 2.8, 4.2), "duneshell": (3.5, 3.0, 4.0), "sunhorn": (3.3, 3.9, 4.2), "prismtail": (3.0, 3.0, 4.7), "cloudmane": (3.7, 4.5, 4.5)}
man = json.load(open(sys.argv[1]))
src = sys.argv[2]
data = {"id": man["id"], "envelope": ENV[man["id"]], "parts": {k: {kk: v[kk] for kk in ("center", "size", "weld", "joint") if kk in v} for k, v in man["parts"].items()}}
code = open('/mnt/project-files/blender/tools/template_builder.luau').read()
code = code.replace("DATA_JSON", json.dumps(json.dumps(data))).replace("SOURCE_NAME", json.dumps(src))
print(code)
