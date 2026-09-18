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


MAX_BODY_BYTES = 2 * 1024 * 1024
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


class FetchTimeout(FetchError):
    code = "timeout"
    status_code = 504
    message = "the page took too long to respond"


class UpstreamError(FetchError):
    code = "upstream_error"
    status_code = 502
    message = "the website returned an error"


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


def request_once(url: str, address: str, timeout: float) -> FetchResponse:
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
                "Accept": "text/html",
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


def _decoded_body(response: FetchResponse) -> bytes:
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
            if compressed_size > MAX_BODY_BYTES:
                raise TooLarge
            if decompressor is None:
                body.extend(chunk)
            else:
                pending = chunk
                while pending:
                    remaining = MAX_BODY_BYTES - len(body)
                    body.extend(decompressor.decompress(pending, remaining + 1))
                    if len(body) > MAX_BODY_BYTES:
                        raise TooLarge
                    pending = decompressor.unconsumed_tail
            if len(body) > MAX_BODY_BYTES:
                raise TooLarge
        if decompressor:
            body.extend(decompressor.flush(MAX_BODY_BYTES - len(body) + 1))
            if not decompressor.eof or decompressor.unused_data:
                raise FetchFailed
    except zlib.error as error:
        raise FetchFailed from error

    if len(body) > MAX_BODY_BYTES:
        raise TooLarge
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


def fetch_html(
    url: str,
    *,
    resolver: Resolver = resolve_addresses,
    requester: Requester = request_once,
    clock: Callable[[], float] = time.monotonic,
) -> str:
    deadline = clock() + TOTAL_TIMEOUT_SECONDS
    current_url = url
    seen: set[str] = set()

    for redirect_count in range(MAX_REDIRECTS + 1):
        parsed, port = _parsed_url(current_url)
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
            raise UpstreamError

        content_type = response.headers.get("content-type", "")
        if content_type.split(";", 1)[0].strip().lower() != "text/html":
            _close_response(response)
            raise FetchFailed
        try:
            try:
                body = _decoded_body(response)
            except (socket.timeout, TimeoutError) as error:
                raise FetchTimeout from error
            except (OSError, http.client.HTTPException) as error:
                raise FetchFailed from error
        finally:
            _close_response(response)
        if clock() > deadline:
            raise FetchTimeout
        return _decode_html(body, content_type)

    raise FetchFailed
