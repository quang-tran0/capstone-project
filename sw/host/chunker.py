"""Split a text document into chunks for the on-board database.

A section is a title underlined with '-' or '=' and its body. Each chunk starts with the
section title, so every chunk carries its topic, and holds whole top-level items (a bullet
with its sub-bullets, a paragraph, a code block) while it fits MAX_TOKENS model tokens,
<s> and </s> included. Longer items are split by lines, then by words.
"""

import re
from dataclasses import dataclass
from pathlib import Path

MAX_TOKENS = 128


@dataclass
class Chunk:
    title: str
    text: str


def _sections(text):
    lines = text.splitlines()
    sections, title, body = [], "", []
    i = 0
    while i < len(lines):
        if (
            i + 1 < len(lines)
            and lines[i].strip()
            and re.fullmatch(r"[-=]{3,}", lines[i + 1].strip())
        ):
            if title or any(line.strip() for line in body):
                sections.append((title, body))
            title, body = lines[i].strip(), []
            i += 2
            continue
        body.append(lines[i])
        i += 1
    if title or any(line.strip() for line in body):
        sections.append((title, body))
    return sections


def _items(body):
    """Top-level items: a bullet with its continuation / sub-bullets, a paragraph, a code block."""
    items, current = [], []
    for line in body:
        if not line.strip():
            if current:
                items.append(current)
                current = []
            continue
        top = line.startswith("- ") or (
            not line.startswith(" ") and current and not current[0].startswith("- ")
        )
        if top and current and line.startswith("- "):
            items.append(current)
            current = []
        current.append(line.rstrip())
    if current:
        items.append(current)
    return items


def chunk_text(text, tokenizer, max_tokens=MAX_TOKENS):
    def size(s):
        return len(tokenizer(s)["input_ids"])

    chunks = []
    for title, body in _sections(text):
        head = title + "\n" if title else ""
        units = []
        for item in _items(body):
            block = "\n".join(item)
            if size(head + block) <= max_tokens:
                units.append(block)
                continue
            for line in item:  # too long: by lines, then by words
                if size(head + line) <= max_tokens:
                    units.append(line)
                    continue
                words, part = line.split(" "), ""
                for w in words:
                    trial = (part + " " + w) if part else w
                    if part and size(head + trial) > max_tokens:
                        units.append(part)
                        part = w
                    else:
                        part = trial
                if part:
                    units.append(part)
        current = ""
        for u in units:
            trial = (current + "\n" + u) if current else u
            if current and size(head + trial) > max_tokens:
                chunks.append(Chunk(title, head + current))
                current = u
            else:
                current = trial
        if current:
            chunks.append(Chunk(title, head + current))
        elif title and not units:
            chunks.append(Chunk(title, title))
    return chunks


def chunk_file(path, tokenizer, max_tokens=MAX_TOKENS):
    return chunk_text(Path(path).read_text(encoding="utf-8"), tokenizer, max_tokens)


if __name__ == "__main__":
    import sys

    from transformers import AutoTokenizer

    sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
    from model.golden.config import MODEL_ID

    tok = AutoTokenizer.from_pretrained(MODEL_ID, local_files_only=True)
    chunks = chunk_file(sys.argv[1], tok)
    for i, c in enumerate(chunks):
        print(f"--- {i} ({len(tok(c.text)['input_ids'])} tokens) [{c.title}]\n{c.text}")
    print(f"\n{len(chunks)} chunks")
