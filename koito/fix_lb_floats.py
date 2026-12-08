# Builds a zip with only the listens whose listened_at came as a decimal (e.g. 1795609303.0),
# converted to integers, so Koito can re-import them without duplicating the ones already in.
import json, re, sys, zipfile
src, dst = sys.argv[1], sys.argv[2]
pat = re.compile(rb'"listened_at"\s*:\s*\d+\.\d+')
total = 0
with zipfile.ZipFile(src) as zin, zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED) as zout:
    for info in zin.infolist():
        if not (info.filename.startswith("listens/") and info.filename.endswith(".jsonl")):
            continue
        out = []
        for line in zin.read(info).splitlines():
            if pat.search(line):
                obj = json.loads(line)
                obj["listened_at"] = int(obj["listened_at"])
                out.append(json.dumps(obj, ensure_ascii=False).encode())
        if out:
            zout.writestr(info.filename, b"\n".join(out) + b"\n")
            total += len(out)
print(f"{total} listens fixed -> {dst}")
