"""Check the local destinations used by the player homepage and its guide."""

from pathlib import Path
import re
from xml.etree import ElementTree


ROOT = Path(__file__).resolve().parents[1]
HOME = ROOT / "README.md"
GUIDE = ROOT / "docs" / "game-guide.md"


def test_player_documentation_links():
    for source in (HOME, GUIDE):
        text = source.read_text(encoding="utf-8")
        links = re.findall(r'(?:\]\(|href=")([^")]+)', text)
        assert links
        for link in links:
            if link.startswith("https://"):
                continue
            path, _, anchor = link.partition("#")
            target = (source.parent / path).resolve() if path else source
            assert target.is_relative_to(ROOT) and target.is_file(), (source, link)
            if anchor:
                # These pages link to plain Chinese headings, with no punctuation.
                headings = re.findall(r"^#+ (.+)$", target.read_text(encoding="utf-8"), re.M)
                assert anchor in headings, (source, link)


def test_homepage_images_are_local_and_described():
    text = HOME.read_text(encoding="utf-8")
    images = re.findall(r"<img\b[^>]*>", text)
    assert images
    showcase = ROOT / "docs" / "showcase"
    for tag in images:
        attrs = dict(re.findall(r'(\w+)="([^"]*)"', tag))
        assert attrs["alt"].strip()
        path = (ROOT / attrs["src"]).resolve()
        assert path.parent == showcase and path.is_file(), tag
        if path.suffix == ".svg":
            svg = ElementTree.parse(path).getroot()
            assert svg.tag == "{http://www.w3.org/2000/svg}svg"
            assert svg.get("viewBox")
        else:
            assert path.suffix in {".jpg", ".png"} and path.stat().st_size > 0
