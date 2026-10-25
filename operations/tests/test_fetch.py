import gzip
import socket

import pytest

from app.fetch import (
    MAX_IMAGE_BYTES,
    MAX_BODY_BYTES,
    BlockedAddress,
    SiteBlocked,
    FetchFailed,
    FetchResponse,
    FetchTimeout,
    InvalidURL,
    RateLimiter,
    TooLarge,
    fetch_html,
    fetch_image,
)


def resolver_for(*addresses: str):
    def resolve(_host: str, _port: int) -> list[str]:
        return list(addresses)

    return resolve


def html_response(body: bytes = b"<html></html>") -> FetchResponse:
    return FetchResponse(200, {"content-type": "text/html"}, [body])


@pytest.mark.parametrize(
    "address",
    [
        "127.0.0.1",
        "::1",
        "10.0.0.1",
        "192.168.1.1",
        "fc00::1",
        "fe80::1",
        "169.254.169.254",
    ],
)
def test_blocks_non_public_addresses(address: str) -> None:
    with pytest.raises(BlockedAddress):
        fetch_html(
            "http://example.com/recipe",
            resolver=resolver_for(address),
            requester=lambda *_: html_response(),
        )


def test_blocks_redirect_to_private_address() -> None:
    responses = iter(
        [
            FetchResponse(
                302,
                {"location": "http://internal.example/secret"},
                [],
            )
        ]
    )

    def resolve(host: str, _port: int) -> list[str]:
        return ["93.184.216.34"] if host == "example.com" else ["10.0.0.1"]

    with pytest.raises(BlockedAddress):
        fetch_html(
            "https://example.com/recipe",
            resolver=resolve,
            requester=lambda *_: next(responses),
        )


def test_distinguishes_site_403_from_other_upstream_errors() -> None:
    with pytest.raises(SiteBlocked):
        fetch_html(
            "https://example.com/recipe",
            resolver=resolver_for("93.184.216.34"),
            requester=lambda *_: FetchResponse(403, {}, []),
        )


def test_rejects_redirect_loop() -> None:
    response = FetchResponse(302, {"location": "/recipe"}, [])

    with pytest.raises(FetchFailed):
        fetch_html(
            "https://example.com/recipe",
            resolver=resolver_for("93.184.216.34"),
            requester=lambda *_: response,
        )


def test_rejects_oversized_uncompressed_body() -> None:
    body = b"x" * (MAX_BODY_BYTES + 1)

    with pytest.raises(TooLarge):
        fetch_html(
            "https://example.com/recipe",
            resolver=resolver_for("93.184.216.34"),
            requester=lambda *_: html_response(body),
        )


def test_rejects_oversized_compressed_body_after_decompression() -> None:
    body = gzip.compress(b"x" * (MAX_BODY_BYTES + 1))
    response = FetchResponse(
        200,
        {"content-type": "text/html", "content-encoding": "gzip"},
        [body],
    )

    with pytest.raises(TooLarge):
        fetch_html(
            "https://example.com/recipe",
            resolver=resolver_for("93.184.216.34"),
            requester=lambda *_: response,
        )


def test_fetch_image_returns_supported_raster() -> None:
    response = FetchResponse(200, {"content-type": "image/jpeg"}, [b"jpeg"])

    body, content_type = fetch_image(
        "https://example.com/cover.jpg",
        resolver=resolver_for("93.184.216.34"),
        requester=lambda *_: response,
    )

    assert body == b"jpeg"
    assert content_type == "image/jpeg"


def test_fetch_image_rejects_non_image() -> None:
    with pytest.raises(FetchFailed):
        fetch_image(
            "https://example.com/not-an-image",
            resolver=resolver_for("93.184.216.34"),
            requester=lambda *_: html_response(),
        )


def test_fetch_image_rejects_oversized_body() -> None:
    response = FetchResponse(
        200,
        {"content-type": "image/png"},
        [b"x" * (MAX_IMAGE_BYTES + 1)],
    )

    with pytest.raises(TooLarge):
        fetch_image(
            "https://example.com/cover.png",
            resolver=resolver_for("93.184.216.34"),
            requester=lambda *_: response,
        )


def test_fetch_image_blocks_redirect_to_private_address() -> None:
    response = FetchResponse(
        302,
        {"location": "http://internal.example/cover.jpg"},
        [],
    )

    def resolve(host: str, _port: int) -> list[str]:
        return ["93.184.216.34"] if host == "example.com" else ["10.0.0.1"]

    with pytest.raises(BlockedAddress):
        fetch_image(
            "https://example.com/cover.jpg",
            resolver=resolve,
            requester=lambda *_: response,
        )


def test_times_out_when_network_stalls() -> None:
    def timeout(*_args):
        raise socket.timeout

    with pytest.raises(FetchTimeout):
        fetch_html(
            "https://example.com/recipe",
            resolver=resolver_for("93.184.216.34"),
            requester=timeout,
        )


def test_times_out_when_dns_uses_total_budget() -> None:
    now = [0.0]

    def resolve(_host: str, _port: int) -> list[str]:
        now[0] = 11.0
        return ["93.184.216.34"]

    with pytest.raises(FetchTimeout):
        fetch_html(
            "https://example.com/recipe",
            resolver=resolve,
            requester=lambda *_: html_response(),
            clock=lambda: now[0],
        )


@pytest.mark.parametrize(
    "url",
    ["file:///etc/passwd", "https://example.com:444/recipe", "https:///recipe"],
)
def test_rejects_invalid_urls(url: str) -> None:
    with pytest.raises(InvalidURL):
        fetch_html(url)


def test_rate_limiter_rejects_sixth_request_in_window() -> None:
    now = [10.0]
    limiter = RateLimiter(limit=5, window_seconds=60, clock=lambda: now[0])

    assert [limiter.allow("user-id") for _ in range(6)] == [
        True,
        True,
        True,
        True,
        True,
        False,
    ]

    now[0] = 71.0
    assert limiter.allow("user-id")
