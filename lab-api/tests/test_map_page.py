"""The page files and the "last seen" text. No cluster and no browser needed."""

import re
import unittest
from types import SimpleNamespace

from app import overview
from app.overview_core import age_text


class AgeText(unittest.TestCase):
    def test_never(self):
        self.assertEqual(age_text(None), "Unknown")

    def test_seconds(self):
        self.assertEqual(age_text(0), "0 sec ago")
        self.assertEqual(age_text(59), "59 sec ago")

    def test_minutes(self):
        self.assertEqual(age_text(60), "1 min ago")
        self.assertEqual(age_text(3599), "59 min ago")

    def test_hours(self):
        self.assertEqual(age_text(3600), "1 h ago")
        self.assertEqual(age_text(86399), "23 h ago")

    def test_days(self):
        self.assertEqual(age_text(86400), "1 d ago")
        self.assertEqual(age_text(700000), "8 d ago")


class Page(unittest.TestCase):
    def get(self, path):
        return overview.page(SimpleNamespace(url=SimpleNamespace(path=path)))

    def test_every_page_file_is_in_the_image(self):
        for path, name in overview.PAGE_FILES.items():
            self.assertTrue((overview.PAGE_DIR / name).is_file(), name)
            self.assertEqual(self.get(path).headers["cache-control"], "no-cache")

    def test_html_only_links_to_files_we_serve(self):
        html = (overview.PAGE_DIR / overview.PAGE_FILES["/"]).read_text(encoding="utf-8")
        for link in re.findall(r'(?:href|src)="([^"]+)"', html):
            if not link.startswith("#"):  # #map and #list are places on this page
                self.assertIn(link, overview.PAGE_FILES)

    def test_every_page_file_has_a_route(self):
        routes = {getattr(route, "path", None) for route in overview.app.routes}
        self.assertLessEqual(set(overview.PAGE_FILES), routes)

    def test_page_only_reads_and_never_builds_html_from_data(self):
        for file in overview.PAGE_DIR.glob("*.js"):
            script = file.read_text(encoding="utf-8")
            for word in ("innerHTML", "insertAdjacentHTML", "POST"):
                self.assertNotIn(word, script, file.name)


if __name__ == "__main__":
    unittest.main()