import ipaddress
import json
import resource
import socket
import sys

from .fetch import resolve_social_share
from .social_import import MAX_METADATA_BYTES
from .social_post import caption_source


def _public_destination(address: tuple, family: int = 0) -> tuple:
    host, port, *rest = address
    try:
        candidate = ipaddress.ip_address(host.split("%", 1)[0])
    except ValueError:
        records = socket.getaddrinfo(host, port, family=family, type=socket.SOCK_STREAM)
        if not records:
            raise OSError("no destination addresses")
        addresses = [ipaddress.ip_address(record[4][0]) for record in records]
        if not all(ip.is_global for ip in addresses):
            raise OSError("blocked destination address")
        return (str(addresses[0]), port, *rest)
    if not candidate.is_global:
        raise OSError("blocked destination address")
    return address


def _guard_sockets() -> None:
    original_connect = socket.socket.connect
    original_connect_ex = socket.socket.connect_ex

    def connect(self, address):
        if self.family not in {socket.AF_INET, socket.AF_INET6}:
            raise OSError("unsupported socket family")
        return original_connect(self, _public_destination(address, self.family))

    def connect_ex(self, address):
        if self.family not in {socket.AF_INET, socket.AF_INET6}:
            raise OSError("unsupported socket family")
        return original_connect_ex(self, _public_destination(address, self.family))

    socket.socket.connect = connect
    socket.socket.connect_ex = connect_ex


def main() -> int:
    if len(sys.argv) != 2:
        return 2
    resource.setrlimit(resource.RLIMIT_FSIZE, (MAX_METADATA_BYTES, MAX_METADATA_BYTES))
    _guard_sockets()
    from yt_dlp import YoutubeDL
    from yt_dlp.globals import plugin_dirs

    plugin_dirs.value = []
    url = sys.argv[1]
    source = caption_source(url)
    if source is not None and source.is_share_link:
        source = resolve_social_share(source)
        url = source.url

    with YoutubeDL({
        "quiet": True,
        "no_warnings": True,
        "skip_download": True,
        "noplaylist": True,
        "cachedir": False,
        "socket_timeout": 8,
        "retries": 0,
        "extractor_retries": 0,
        "js_runtimes": {},
    }) as downloader:
        info = downloader.extract_info(url, download=False)
    if not isinstance(info, dict) or info.get("_type") == "playlist":
        return 1
    selected = {name: info.get(name) for name in ("description", "uploader", "channel", "thumbnail")}
    if source is not None:
        selected["source_url"] = source.url
    encoded = json.dumps(selected, ensure_ascii=False).encode("utf-8")
    if len(encoded) > MAX_METADATA_BYTES:
        return 1
    sys.stdout.buffer.write(encoded)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception:
        raise SystemExit(1)
