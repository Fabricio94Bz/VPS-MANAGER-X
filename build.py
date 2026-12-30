from pathlib import Path
base = Path(__file__).resolve().parent
src = base / "src"
template = (src / "installer.in").read_text(encoding="utf-8")
blocks = []
for name in ("manager", "helper", "guard", "web.py", "x.js", "index.html", "base.sh", "site.sh", "limits.sh", "udpgw.sh", "transportes.sh"):
    data = ((base if name == "transportes.sh" else src) / name).read_text(encoding="utf-8").rstrip("\n")
    assert "VPSMX_FILE_END" not in data
    blocks.append(f"cat > {name} <<'VPSMX_FILE_END'\n{data}\nVPSMX_FILE_END")
(base / "install.sh").write_bytes(template.replace("# FILES", "\n".join(blocks)).encode("utf-8"))
