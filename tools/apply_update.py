import pathlib, sys
text = pathlib.Path(sys.argv[1]).read_text()
root = pathlib.Path(__file__).resolve().parent.parent
current, lines, written = None, [], []
for line in text.splitlines():
    if line.startswith("=== FILE: ") and line.endswith(" ==="):
        current, lines = line[10:-4].strip(), []
    elif line == "=== END ===" and current:
        path = root / current
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("\n".join(lines) + "\n")
        written.append((current, len(lines)))
        current = None
    elif current is not None:
        lines.append(line)
for name, n in written:
    print(f"{n:5d}  {name}")
if current:
    print("FEHLER: letzte Datei ohne === END ===")
