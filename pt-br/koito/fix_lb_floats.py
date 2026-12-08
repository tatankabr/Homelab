# Gera um zip só com as escutas cujo listened_at veio como decimal (ex.: 1795609303.0),
# convertidas para inteiro, para o Koito reimportar sem duplicar as que já entraram.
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
print(f"{total} escutas corrigidas -> {dst}")
