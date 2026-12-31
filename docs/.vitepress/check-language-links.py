"""Check the language switch on every DAViewer page produced by VitePress."""
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urlsplit

DIST = Path(__file__).resolve().parent / "dist"
BASE = "/DAViewer/"


class LanguageLinks(HTMLParser):
    def __init__(self):
        super().__init__()
        self.switches = []

    def handle_starttag(self, tag, attrs):
        values = dict(attrs)
        if tag == "a" and "data-language-link" in values:
            self.switches.append(values)


def route_for(file):
    route = file.relative_to(DIST).as_posix()
    return route.removesuffix("index.html") if file.name == "index.html" else route


def main():
    pages = {
        route_for(file): file
        for file in DIST.rglob("*.html")
        if file != DIST / "404.html"
    }
    if not pages or not {"", "en/"} <= pages.keys():
        raise SystemExit("Build the site before checking language links.")
    for route, file in sorted(pages.items()):
        english = route.startswith("en/")
        other = route.removeprefix("en/") if english else "en/" + route
        paired = other in pages
        homepage = "" if english else "en/"
        expected = BASE + (other if paired else homepage)
        parser = LanguageLinks()
        parser.feed(file.read_text(encoding="utf-8"))
        if len(parser.switches) != 1:
            raise SystemExit(f"{route}: expected one language switch")
        link = parser.switches[0]
        if (urlsplit(link.get("href", "")).path != expected
                or link["data-language-link"] != ("counterpart" if paired else "homepage")
                or link.get("hreflang") != ("zh-CN" if english else "en")):
            raise SystemExit(f"{route}: expected {expected}, got {link}")
    print(f"Checked language links on {len(pages)} rendered pages.")


if __name__ == "__main__":
    main()
