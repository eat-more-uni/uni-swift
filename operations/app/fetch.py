import http.client
import ipaddress
import socket
import ssl
import time
import zlib
from collections import defaultdict, deque
from collections.abc import Callable, Iterable
from dataclasses import dataclass
from threading import Lock
from urllib.parse import SplitResult, urljoin, urlsplit, urlunsplit

from .social_post import DIRECT_POST_MESSAGE, CaptionSource, caption_platform, caption_source


MAX_BODY_BYTES = 2 * 1024 * 1024
MAX_IMAGE_BYTES = 10 * 1024 * 1024
MAX_REDIRECTS = 3
TOTAL_TIMEOUT_SECONDS = 10
USER_AGENT = "UniRecipeImporter/1.0"


class FetchError(Exception):
    code = "fetch_failed"
    status_code = 502
    message = "could not fetch that URL"


class InvalidURL(FetchError):
    code = "invalid_url"
    status_code = 422
    message = "enter a valid HTTP or HTTPS URL"


class BlockedAddress(FetchError):
    code = "blocked_address"
    status_code = 422
    message = "that address is not allowed"


class FetchFailed(FetchError):
    pass


class TooLarge(FetchError):
    code = "too_large"
    status_code = 413
    message = "the page is larger than 2 MB"


class ImageTooLarge(TooLarge):
    message = "the cover image is larger than 10 MB"


class FetchTimeout(FetchError):
    code = "timeout"
    status_code = 504
    message = "the page took too long to respond"


class UpstreamError(FetchError):
    code = "upstream_error"
    status_code = 502
    message = "the website returned an error"


class SiteBlocked(FetchError):
    code = "site_blocked"
    status_code = 502
    message = "Uni was blocked from reading this site. Try importing via text or sharing directly to Uni."


class SocialPostLinkRequired(FetchError):
    code = "unsupported_social_link"
    status_code = 422
    message = DIRECT_POST_MESSAGE


@dataclass(frozen=True)
class FetchResponse:
    status: int
    headers: dict[str, str]
    chunks: Iterable[bytes]
    close: Callable[[], None] | None = None


Resolver = Callable[[str, int], list[str]]
Requester = Callable[[str, str, float], FetchResponse]


class RateLimiter:
    def __init__(
        self,
        limit: int = 5,
        window_seconds: float = 60,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self.limit = limit
        self.window_seconds = window_seconds
        self.clock = clock
        self.requests: dict[str, deque[float]] = defaultdict(deque)
        self.lock = Lock()

    def allow(self, user_id: str) -> bool:
        with self.lock:
            now = self.clock()
            requests = self.requests[user_id]
            while requests and requests[0] <= now - self.window_seconds:
                requests.popleft()
            if len(requests) >= self.limit:
                return False
            requests.append(now)
            return True


def resolve_addresses(host: str, port: int) -> list[str]:
    records = socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)
    return list(dict.fromkeys(record[4][0] for record in records))


def _parsed_url(url: str) -> tuple[SplitResult, int]:
    try:
        parsed = urlsplit(url)
        port = parsed.port
    except ValueError as error:
        raise InvalidURL from error

    if (
        parsed.scheme not in {"http", "https"}
        or not parsed.hostname
        or parsed.username is not None
        or parsed.password is not None
        or parsed.fragment
    ):
        raise InvalidURL

    standard_port = 80 if parsed.scheme == "http" else 443
    if port is not None and port != standard_port:
        raise InvalidURL
    return parsed, standard_port


def _validated_addresses(resolver: Resolver, host: str, port: int) -> list[str]:
    try:
        addresses = resolver(host, port)
    except (OSError, UnicodeError) as error:
        raise FetchFailed from error
    if not addresses:
        raise FetchFailed

    for address in addresses:
        try:
            candidate = ipaddress.ip_address(address)
        except ValueError as error:
            raise FetchFailed from error
        if not candidate.is_global:
            raise BlockedAddress
    return addresses


class _PinnedHTTPConnection(http.client.HTTPConnection):
    def __init__(self, host: str, port: int, address: str, timeout: float) -> None:
        super().__init__(host, port, timeout=timeout)
        self.address = address

    def connect(self) -> None:
        self.sock = socket.create_connection(
            (self.address, self.port),
            self.timeout,
            self.source_address,
        )


class _PinnedHTTPSConnection(http.client.HTTPSConnection):
    def __init__(self, host: str, port: int, address: str, timeout: float) -> None:
        super().__init__(
            host,
            port,
            timeout=timeout,
            context=ssl.create_default_context(),
        )
        self.address = address

    def connect(self) -> None:
        self.sock = socket.create_connection(
            (self.address, self.port),
            self.timeout,
            self.source_address,
        )
        self.sock = self._context.wrap_socket(self.sock, server_hostname=self.host)


def _request_once(
    url: str,
    address: str,
    timeout: float,
    accept: str,
) -> FetchResponse:
    parsed, port = _parsed_url(url)
    connection_type = (
        _PinnedHTTPSConnection if parsed.scheme == "https" else _PinnedHTTPConnection
    )
    connection = connection_type(parsed.hostname or "", port, address, timeout)
    path = urlunsplit(("", "", parsed.path or "/", parsed.query, ""))
    try:
        connection.request(
            "GET",
            path,
            headers={
                "Accept": accept,
                "Accept-Encoding": "gzip, deflate",
                "User-Agent": USER_AGENT,
            },
        )
        response = connection.getresponse()
    except Exception:
        connection.close()
        raise
    headers = {name.lower(): value for name, value in response.getheaders()}
    deadline = time.monotonic() + timeout

    def chunks() -> Iterable[bytes]:
        try:
            while True:
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise socket.timeout
                if connection.sock is not None:
                    connection.sock.settimeout(remaining)
                chunk = response.read(64 * 1024)
                if not chunk:
                    break
                yield chunk
        finally:
            connection.close()

    return FetchResponse(response.status, headers, chunks(), connection.close)


def request_once(url: str, address: str, timeout: float) -> FetchResponse:
    return _request_once(url, address, timeout, "text/html")


def request_image_once(url: str, address: str, timeout: float) -> FetchResponse:
    return _request_once(url, address, timeout, "image/*")


def _decoded_body(
    response: FetchResponse,
    max_bytes: int = MAX_BODY_BYTES,
    too_large: type[TooLarge] = TooLarge,
) -> bytes:
    encoding = response.headers.get("content-encoding", "").lower()
    if encoding in {"", "identity"}:
        decompressor = None
    elif encoding == "gzip":
        decompressor = zlib.decompressobj(16 + zlib.MAX_WBITS)
    elif encoding == "deflate":
        decompressor = zlib.decompressobj()
    else:
        raise FetchFailed

    compressed_size = 0
    body = bytearray()
    try:
        for chunk in response.chunks:
            compressed_size += len(chunk)
            if compressed_size > max_bytes:
                raise too_large
            if decompressor is None:
                body.extend(chunk)
            else:
                pending = chunk
                while pending:
                    remaining = max_bytes - len(body)
                    body.extend(decompressor.decompress(pending, remaining + 1))
                    if len(body) > max_bytes:
                        raise too_large
                    pending = decompressor.unconsumed_tail
            if len(body) > max_bytes:
                raise too_large
        if decompressor:
            body.extend(decompressor.flush(max_bytes - len(body) + 1))
            if not decompressor.eof or decompressor.unused_data:
                raise FetchFailed
    except zlib.error as error:
        raise FetchFailed from error

    if len(body) > max_bytes:
        raise too_large
    return bytes(body)


def _decode_html(body: bytes, content_type: str) -> str:
    charset = "utf-8"
    for parameter in content_type.split(";")[1:]:
        name, separator, value = parameter.strip().partition("=")
        if separator and name.lower() == "charset":
            charset = value.strip(' "')
    try:
        return body.decode(charset, errors="replace")
    except LookupError:
        return body.decode("utf-8", errors="replace")


def _close_response(response: FetchResponse) -> None:
    if response.close is not None:
        response.close()


def resolve_social_share(
    source: CaptionSource,
    *,
    resolver: Resolver = resolve_addresses,
    requester: Requester = request_once,
    clock: Callable[[], float] = time.monotonic,
) -> CaptionSource:
    deadline = clock() + TOTAL_TIMEOUT_SECONDS
    platform = caption_platform(urlsplit(source.url).hostname or "")
    visited: set[str] = set()
    for _ in range(MAX_REDIRECTS):
        if not source.is_share_link:
            return source
        if source.url in visited:
            raise FetchFailed
        visited.add(source.url)
        parsed, port = _parsed_url(source.url)
        addresses = _validated_addresses(resolver, parsed.hostname or "", port)
        remaining = deadline - clock()
        if remaining <= 0:
            raise FetchTimeout
        response = requester(source.url, addresses[0], remaining)
        try:
            location = response.headers.get("location")
            if response.status not in {301, 302, 303, 307, 308} or not location:
                raise FetchFailed
            target = urljoin(source.url, location)
            if caption_platform(urlsplit(target).hostname or "") != platform:
                raise SocialPostLinkRequired
            resolved = caption_source(target)
            if resolved is None:
                raise SocialPostLinkRequired
        finally:
            _close_response(response)
        if not resolved.is_share_link:
            return resolved
        source = resolved
    raise FetchFailed


def _fetch(
    url: str,
    *,
    resolver: Resolver,
    requester: Requester,
    clock: Callable[[], float],
    accepted_content_types: set[str],
    max_bytes: int,
    too_large: type[TooLarge],
) -> tuple[bytes, str]:
    deadline = clock() + TOTAL_TIMEOUT_SECONDS
    current_url = url
    seen: set[str] = set()

    for redirect_count in range(MAX_REDIRECTS + 1):
        parsed, port = _parsed_url(current_url)
        # Ordinary website redirects must not fetch TikTok or Instagram pages.
        if "text/html" in accepted_content_types and caption_platform(parsed.hostname or ""):
            raise SocialPostLinkRequired
        normalized = parsed.geturl()
        if normalized in seen:
            raise FetchFailed
        seen.add(normalized)

        addresses = _validated_addresses(resolver, parsed.hostname or "", port)
        remaining = deadline - clock()
        if remaining <= 0:
            raise FetchTimeout
        try:
            response = requester(current_url, addresses[0], remaining)
        except (socket.timeout, TimeoutError) as error:
            raise FetchTimeout from error
        except FetchError:
            raise
        except (OSError, http.client.HTTPException, ssl.SSLError) as error:
            raise FetchFailed from error

        if response.status in {301, 302, 303, 307, 308}:
            _close_response(response)
            if redirect_count == MAX_REDIRECTS:
                raise FetchFailed
            location = response.headers.get("location")
            if not location:
                raise FetchFailed
            current_url = urljoin(current_url, location)
            continue
        if not 200 <= response.status < 300:
            _close_response(response)
            if response.status == 403 and "text/html" in accepted_content_types:
                raise SiteBlocked
            raise UpstreamError

        content_type = response.headers.get("content-type", "")
        media_type = content_type.split(";", 1)[0].strip().lower()
        if media_type not in accepted_content_types:
            _close_response(response)
            raise FetchFailed
        try:
            try:
                body = _decoded_body(response, max_bytes, too_large)
            except (socket.timeout, TimeoutError) as error:
                raise FetchTimeout from error
            except (OSError, http.client.HTTPException) as error:
                raise FetchFailed from error
        finally:
            _close_response(response)
        if clock() > deadline:
            raise FetchTimeout
        return body, content_type

    raise FetchFailed


def fetch_html(
    url: str,
    *,
    resolver: Resolver = resolve_addresses,
    requester: Requester = request_once,
    clock: Callable[[], float] = time.monotonic,
) -> str:
    body, content_type = _fetch(
        url,
        resolver=resolver,
        requester=requester,
        clock=clock,
        accepted_content_types={"text/html"},
        max_bytes=MAX_BODY_BYTES,
        too_large=TooLarge,
    )
    return _decode_html(body, content_type)


def fetch_image(
    url: str,
    *,
    resolver: Resolver = resolve_addresses,
    requester: Requester = request_image_once,
    clock: Callable[[], float] = time.monotonic,
) -> tuple[bytes, str]:
    body, content_type = _fetch(
        url,
        resolver=resolver,
        requester=requester,
        clock=clock,
        accepted_content_types={
            "image/heic",
            "image/heif",
            "image/jpeg",
            "image/png",
            "image/webp",
        },
        max_bytes=MAX_IMAGE_BYTES,
        too_large=ImageTooLarge,
    )
    return body, content_type.split(";", 1)[0].strip().lower()
