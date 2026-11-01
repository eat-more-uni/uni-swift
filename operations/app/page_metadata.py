import ipaddress
import re
from dataclasses import dataclass
from html.parser import HTMLParser
from typing import Any
from urllib.parse import urljoin, urlsplit


POST_MARKERS = ("post-body", "entry-content", "recipe-card", "post-content", "article-body")
IMAGE_PATH = re.compile(r"\.(?:jpe?g|png|webp|heic|heif)(?:$|\?)", re.I)
VOID_TAGS = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"}


def safe_image_url(value: str | None, source_url: str) -> str | None:
    if not value or len(value) > 2048 or any(ord(char) < 32 or ord(char) == 127 for char in value):
        return None
    resolved = urljoin(source_url, value.strip())
    try:
        parsed = urlsplit(resolved)
        host = parsed.hostname
        port = parsed.port
    except ValueError:
        return None
    if (
        parsed.scheme not in {"http", "https"}
        or not host
        or parsed.username is not None
        or parsed.password is not None
        or parsed.fragment
        or port not in (None, 80 if parsed.scheme == "http" else 443)
        or len(resolved) > 2048
        or host == "localhost"
        or host.endswith(".localhost")
    ):
        return None
    try:
        if not ipaddress.ip_address(host).is_global:
            return None
    except ValueError:
        pass
    return resolved


@dataclass(frozen=True)
class PageMetadata:
    image_url: str | None
    source_name: str | None
    tags: tuple[str, ...]


def enrich_recipe(result: dict[str, Any], metadata: PageMetadata) -> dict[str, Any]:
    for name, value, warning in (
        ("image_url", metadata.image_url, "missing_image"),
        ("source_name", metadata.source_name, "missing_source_name"),
    ):
        if value and not result.get(name):
            result[name] = value
            result["warnings"] = [item for item in result.get("warnings", []) if item != warning]
    if metadata.tags and not result.get("tags"):
        result["tags"] = list(metadata.tags)
    return result


class _PageMetadataParser(HTMLParser):
    def __init__(self, source_url: str) -> None:
        super().__init__(convert_charrefs=True)
        self.source_url = source_url
        self.stack: list[tuple[str, bool, str | None]] = []
        self.post_image: str | None = None
        self.meta_images: dict[str, str] = {}
        self.source_name: str | None = None
        self.tags: list[str] = []
        self.tag_parts: list[str] | None = None

    def _add_tag(self, value: str) -> None:
        tag = " ".join(value.split())
        if 1 <= len(tag) <= 40 and len(self.tags) < 10 and tag.casefold() not in {
            item.casefold() for item in self.tags
        }:
            self.tags.append(tag)

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        tag = tag.lower()
        values = {name.lower(): value or "" for name, value in attrs}
        parent_post = self.stack[-1][1] if self.stack else False
        parent_href = self.stack[-1][2] if self.stack else None
        marker = " ".join((values.get("class", ""), values.get("id", ""))).lower()
        in_post = parent_post or tag == "article" or any(part in marker for part in POST_MARKERS)
        href = values.get("href") if tag == "a" else parent_href

        if tag == "meta":
            key = (values.get("property") or values.get("name") or "").lower()
            content = values.get("content", "")
            if key in {"og:image", "og:image:url", "twitter:image"}:
                if candidate := safe_image_url(content, self.source_url):
                    self.meta_images.setdefault(key, candidate)
            elif key == "og:site_name" and content.strip():
                self.source_name = content.strip()[:200]
            elif key == "article:tag":
                self._add_tag(content)
        elif tag == "img" and in_post and self.post_image is None:
            try:
                width = int(values.get("width", "0"))
                height = int(values.get("height", "0"))
            except ValueError:
                width = height = 0
            image_class = marker
            if not ((width and width < 120) or (height and height < 120) or any(
                part in image_class for part in ("avatar", "icon", "logo", "emoji", "advert")
            )):
                image = values.get("data-original") or values.get("data-src") or values.get("src")
                linked = href if href and IMAGE_PATH.search(href) else None
                self.post_image = safe_image_url(linked, self.source_url) or safe_image_url(image, self.source_url)

        if tag == "a" and "tag" in values.get("rel", "").lower().split():
            self.tag_parts = []

        if tag not in VOID_TAGS:
            self.stack.append((tag, in_post, href))

    def handle_endtag(self, tag: str) -> None:
        if tag.lower() == "a" and self.tag_parts is not None:
            self._add_tag("".join(self.tag_parts))
            self.tag_parts = None
        for index in range(len(self.stack) - 1, -1, -1):
            if self.stack[index][0] == tag.lower():
                del self.stack[index:]
                break

    def handle_data(self, data: str) -> None:
        if self.tag_parts is not None:
            self.tag_parts.append(data)


def extract_page_metadata(html: str, source_url: str) -> PageMetadata:
    parser = _PageMetadataParser(source_url)
    parser.feed(html)
    image_url = parser.post_image or next(
        (parser.meta_images[key] for key in ("og:image", "og:image:url", "twitter:image") if key in parser.meta_images),
        None,
    )
    return PageMetadata(image_url=image_url, source_name=parser.source_name, tags=tuple(parser.tags))
