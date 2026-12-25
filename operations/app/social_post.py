import re
from dataclasses import dataclass
from typing import Any
from urllib.parse import urlsplit


DIRECT_POST_MESSAGE = (
    "Use a direct public TikTok video or photo link, or an Instagram post or Reel link. "
    "Profiles and stories aren't supported."
)
TIKTOK_POST = re.compile(r"/(?P<author>@[A-Za-z0-9._-]{1,64})/(?:video|photo)/[0-9]{10,25}/?")
INSTAGRAM_POST = re.compile(r"/(?:p|reel)/[A-Za-z0-9_-]{5,64}/?")
INSTAGRAM_SHARE = re.compile(r"/share/(?:(?:p|reel)/)?[A-Za-z0-9_-]{5,64}/?")
TIKTOK_SHARE = re.compile(r"/t/[A-Za-z0-9]{4,64}/?")
TIKTOK_SHORT = re.compile(r"/[A-Za-z0-9]{4,64}/?")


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
