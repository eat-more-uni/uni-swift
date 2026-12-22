import re
from dataclasses import dataclass
from typing import Any
from urllib.parse import urlsplit

from .ingredient_parser import parse_ingredient

DIRECT_POST_MESSAGE = (
    "Use a direct public TikTok video or photo link, or an Instagram post or Reel link. "
    "Profiles and stories aren't supported."
)
CAPTION_FORMAT_MESSAGE = (
    "Paste the written part of one recipe. Use Ingredients and Instructions headings "
    "with one item or step per line. Uni can't read the video or images."
)
TIKTOK_POST = re.compile(r"/(?P<author>@[A-Za-z0-9._-]{1,64})/(?:video|photo)/[0-9]{10,25}/?")
INSTAGRAM_POST = re.compile(r"/(?:p|reel)/[A-Za-z0-9_-]{5,64}/?")
INSTAGRAM_SHARE = re.compile(r"/share/(?:(?:p|reel)/)?[A-Za-z0-9_-]{5,64}/?")
TIKTOK_SHARE = re.compile(r"/t/[A-Za-z0-9]{4,64}/?")
TIKTOK_SHORT = re.compile(r"/[A-Za-z0-9]{4,64}/?")
HEADING = re.compile(r"(ingredients|instructions|directions|method|steps|notes)\s*:?", re.I)
BULLET = re.compile(r"^(?:[-*]\s+|[•▪]\s*)")
STEP_NUMBER = re.compile(r"^[0-9]{1,3}[.)]\s+")
SECTIONS = {"directions": "instructions", "method": "instructions", "steps": "instructions"}


class CaptionImportError(Exception):
    def __init__(self, code: str, message: str) -> None:
        self.code = code
        self.message = message
        super().__init__(message)


@dataclass(frozen=True)
class CaptionSource:
    url: str
    name: str
    is_share_link: bool = False


def caption_platform(host: str) -> str | None:
    """Recognize platform domains, including unsupported subdomains and short links."""
    # Recognize DNS-equivalent Unicode spellings for blocking, not for accepting links.
    try:
        host = host.encode("idna").decode("ascii").lower().rstrip(".")
    except UnicodeError:
        return None
    for domain, platform in (("tiktok.com", "tiktok"), ("instagram.com", "instagram")):
        if host == domain or host.endswith("." + domain):
            return platform
    return None


def caption_source(url: str) -> CaptionSource | None:
    try:
        parsed = urlsplit(url)
    except ValueError as error:
        raise CaptionImportError("invalid_url", "Enter a valid source URL.") from error
    platform = caption_platform(parsed.hostname or "")
    if platform is None:
        return None
    domain = platform + ".com"
    allowed = {domain, "www." + domain}
    if platform == "tiktok":
        allowed.update({"m.tiktok.com", "vm.tiktok.com", "vt.tiktok.com"})
    if (
        parsed.scheme != "https"
        or parsed.netloc.lower() not in allowed
        or len(url) > 2_048
        or any(c.isspace() or ord(c) < 32 or ord(c) == 127 or c == "\\" for c in url)
    ):
        raise CaptionImportError("unsupported_social_link", DIRECT_POST_MESSAGE)
    host = parsed.netloc.lower()
    path = parsed.path.rstrip("/")
    if platform == "instagram" and INSTAGRAM_SHARE.fullmatch(path):
        return CaptionSource(f"https://www.instagram.com{path}/", "Instagram", is_share_link=True)
    if platform == "tiktok":
        if host in {"vm.tiktok.com", "vt.tiktok.com"}:
            if not TIKTOK_SHORT.fullmatch(path):
                raise CaptionImportError("unsupported_social_link", DIRECT_POST_MESSAGE)
            return CaptionSource(f"https://{host}{path}/", "TikTok", is_share_link=True)
        if TIKTOK_SHARE.fullmatch(path):
            return CaptionSource(f"https://www.tiktok.com{path}/", "TikTok", is_share_link=True)
    pattern = TIKTOK_POST if platform == "tiktok" else INSTAGRAM_POST
    match = pattern.fullmatch(parsed.path)
    if not match:
        raise CaptionImportError("unsupported_social_link", DIRECT_POST_MESSAGE)
    if platform == "tiktok":
        return CaptionSource(f"https://www.tiktok.com{path}", f"TikTok · {match['author']}")
    # Instagram post URLs do not establish the creator's name.
    return CaptionSource(f"https://www.instagram.com{path}/", "Instagram")


def import_pasted_caption(text: str, source: CaptionSource) -> dict[str, Any]:
    """Copy explicit recipe sections; flag ambiguous text instead of guessing."""
    sections: dict[str, list[str]] = {}
    preface: list[str] = []
    active: str | None = None
    after_gap = False
    omitted_text = False
    for raw in text.splitlines():
        line = raw.strip()
        if not line:
            if active and sections[active]:
                after_gap = True
            continue
        if heading := HEADING.fullmatch(line):
            name = heading[1].lower()
            active = SECTIONS.get(name, name)
            if active in sections:
                raise CaptionImportError("social_caption_format", CAPTION_FORMAT_MESSAGE)
            sections[active] = []
            after_gap = False
            continue
        if line.startswith(("#", "@")):
            after_gap = True  # Caption tags aren't recipe entries.
            continue
        if active:
            if after_gap:
                marked_row = BULLET.match(line) or (active == "instructions" and STEP_NUMBER.match(line))
                if not marked_row:
                    # A detached paragraph could be a step or just a post sign-off.
                    omitted_text = True
                    continue
                after_gap = False
            line = BULLET.sub("", line, count=1).strip()
            if active == "instructions":
                line = STEP_NUMBER.sub("", line, count=1).strip()
            if line:
                sections[active].append(line)
        elif not sections:
            preface.append(line)

    ingredients = sections.get("ingredients", [])
    instructions = sections.get("instructions", [])
    if not ingredients and not instructions:
        raise CaptionImportError("no_recipe_found", CAPTION_FORMAT_MESSAGE)
    title = preface[0] if len(preface) == 1 else None
    result: dict[str, Any] = {"source_url": source.url, "source_name": source.name}
    warnings: list[str] = []
    for name, value in (
        ("title", title),
        ("ingredients", [parse_ingredient(line) for line in ingredients]),
        ("instructions", instructions),
    ):
        if value:
            result[name] = value
        else:
            warnings.append(f"missing_{name}")
    if notes := sections.get("notes"):
        result["notes"] = "\n".join(notes)
    warnings.extend(("missing_image", "missing_yield"))
    if omitted_text:
        warnings.append("caption_text_omitted")
    result["warnings"] = warnings
    return result
