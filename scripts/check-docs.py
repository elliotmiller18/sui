#!/usr/bin/env python3
"""Check the maintained doc links and command contract without building the app."""
from pathlib import Path
import re
import sys
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parent.parent
errors = []
source = (ROOT / "Sources/Commands.swift").read_text()
enum = source.split("struct SuiCommandDefinition", 1)[0]
ids = dict(re.findall(r'(\w+)\s*=\s*"([a-z]+\.[a-z]+)"', enum))
definitions = re.findall(r'\.init\(id: \.(\w+), title: "([^"]+)", menu: "([^"]+)"\)', source)
registered = [name for name, _, _ in definitions]
if set(registered) != set(ids) or len(registered) != len(set(registered)):
    errors.append("Commands.swift must define every command ID exactly once")

interactions = (ROOT / "docs/interactions.md").read_text()
rows = {}
for line in interactions.splitlines():
    match = re.match(r'\| `([a-z]+\.[a-z]+)` \| ([^|]+) \|', line)
    if match:
        if match[1] in rows:
            errors.append(f"Duplicate documented command: {match[1]}")
        rows[match[1]] = match[2].strip()
if set(rows) != set(ids.values()):
    errors.append(f"Command inventory differs: missing={sorted(set(ids.values())-set(rows))}, extra={sorted(set(rows)-set(ids.values()))}")
for name, title, menu in definitions:
    expected = f"{menu} → {title}"
    if rows.get(ids[name]) != expected:
        errors.append(f"{ids[name]}: expected documented label '{expected}'")

# Check published Sui docs. Local profiling archives and upstream dependency
# documentation retain their original references.
docs = [
    ROOT / "README.md",
    ROOT / "THIRD_PARTY_NOTICES.md",
    *sorted((ROOT / "docs").glob("*.md")),
    *sorted((ROOT / "assets/solver").rglob("*.md")),
    ROOT / "vendor/TexasSolver-console/README.md",
    ROOT / "vendor/TexasSolver-console/SUI-FORK.md",
    *sorted((ROOT / "vendor/TexasSolver-console/multiway").glob("*.md")),
]

def without_examples(text):
    return re.sub(r"^[ \t]*```[^\n]*\n.*?^[ \t]*```[ \t]*$", "", text, flags=re.M | re.S)

def headings(text):
    result = set()
    counts = {}
    for heading in re.findall(r'^#{1,6}\s+(.+)$', text, re.M):
        slug = re.sub(r'[^\w\- ]', '', heading.lower()).replace(' ', '-')
        count = counts.get(slug, 0)
        counts[slug] = count + 1
        result.add(slug if count == 0 else f"{slug}-{count}")
    return result

for file in docs:
    name = file.relative_to(ROOT)
    text = without_examples(file.read_text())
    for raw in re.findall(r'(?<!!)\[[^\]]*\]\(([^)]+)\)', text):
        target = raw.split(' "', 1)[0].strip('<>')
        if re.match(r'^[a-z]+:', target):
            continue
        path, _, fragment = unquote(target).partition('#')
        linked = (file.parent / path).resolve() if path else file
        if not linked.exists():
            errors.append(f"{name}: missing link target {target}")
        elif fragment and linked.is_file() and linked.suffix == '.md' and fragment not in headings(linked.read_text()):
            errors.append(f"{name}: missing heading {target}")

if errors:
    print('\n'.join(errors), file=sys.stderr)
    sys.exit(1)
print(f"Documentation passed: {len(ids)} command IDs/titles/menu paths match; {len(docs)} document link sets checked.")
