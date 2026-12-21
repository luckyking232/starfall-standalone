"""Compile a supplied Chinese story transcription into paged, offline reading data."""
from pathlib import Path
import re
import unicodedata

_CHAPTER = re.compile(r"^第[一二三四五六七八九十]+幕　(.+)$")
_NO_START = "，。！？、；：…」』】）》”’"


def wrap(line: str, width: int = 76):
    part, used = "", 0
    for char in line:
        size = 1 if unicodedata.east_asian_width(char) in {"Na", "H", "N"} else 2
        if part and used + size > width and char not in _NO_START:
            yield part
            part, used = "", 0
        part += char
        used += size
    if part:
        yield part


def chapters(path: Path):
    rows = path.read_text(encoding="utf-8-sig").splitlines()
    data = []
    for line in rows[rows.index("正文") + 1:]:
        line = line.strip()
        if _CHAPTER.match(line) or line.startswith("附录 ·"):
            data.append({"name": line.split("　")[-1] if _CHAPTER.match(line) else "附录", "pages": []})
            continue
        if not data or not line or line.startswith(("══", "──", "CHAPTER .")):
            continue
        pages = data[-1]["pages"]
        lines = list(wrap(line))
        if not pages or len(pages[-1]) + len(lines) > 10:
            pages.append([])
        for text in lines:
            if len(pages[-1]) >= 10:
                pages.append([])
            pages[-1].append(text)
    if len(data) != 31 or data[-1]["name"] != "附录" or any(not c["pages"] for c in data):
        raise ValueError("Expected 30 nonempty chapters and an appendix")
    return data
