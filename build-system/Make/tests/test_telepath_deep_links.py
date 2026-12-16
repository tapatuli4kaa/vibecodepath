"""telepath's tp://settings links: every link that docs/telepath-deep-links.md lists names a real page and a real row,
and every page and row the code names is listed there.

the pages are the raw values of `TelepathSettingsDeepLinkPage` (SettingsUI/Sources/TelepathDeepLinks.swift); a row is
named beside it in its page's source as `deepLink: "page/row"`. run with
`python3 -m unittest discover -s build-system/Make/tests`.
"""

from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[3]
SOURCES = ROOT / "submodules" / "SettingsUI" / "Sources"
DOCS = ROOT / "docs" / "telepath-deep-links.md"
NAME = r"[a-z0-9]+(?:-[a-z0-9]+)*"


def pages():
    text = (SOURCES / "TelepathDeepLinks.swift").read_text(encoding="utf-8")
    body = text[text.index("public enum TelepathSettingsDeepLinkPage"):]
    body = body[:body.index("\n}\n")]
    return re.findall(r'^    case \w+ = "([^"]*)"$', body, re.M)


def rows():
    result = []
    for path in sorted(SOURCES.glob("Telepath*.swift")):
        result += re.findall(r'deepLink: "([^"]+)"', path.read_text(encoding="utf-8"))
    return result


def documented():
    return re.findall(r"`tp://settings(/[^`]*)?`", DOCS.read_text(encoding="utf-8"))


class TelepathDeepLinksTest(unittest.TestCase):
    def test_pages_are_named(self):
        names = pages()
        self.assertIn("", names, "the root page is missing")
        self.assertEqual(len(names), len(set(names)), "a page is named twice")
        for name in names:
            if name:
                self.assertRegex(name, "^" + NAME + "$")

    def test_rows_name_a_page_and_a_row(self):
        page_names = set(pages())
        names = rows()
        self.assertTrue(names, "no row names any link")
        self.assertEqual(len(names), len(set(names)), "a row link is named twice: " + ", ".join(sorted({n for n in names if names.count(n) > 1})))
        for name in names:
            self.assertRegex(name, "^" + NAME + "/" + NAME + "$", "a row link is not page/row: " + name)
            self.assertIn(name.split("/")[0], page_names, "a row link names no page: " + name)

    def test_docs_list_every_link(self):
        expected = {("/" + page) if page else "" for page in pages()} | {"/" + row for row in rows()}
        listed = documented()
        self.assertEqual(len(listed), len(set(listed)), "docs list a link twice")
        self.assertEqual(set(listed) - expected, set(), "docs list links the code does not have")
        self.assertEqual(expected - set(listed), set(), "docs miss links the code has")


if __name__ == "__main__":
    unittest.main()
