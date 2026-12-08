"""Product URL boundary. The frozen research and inference parser remains independent."""
from __future__ import annotations

import ipaddress
import re
import unicodedata
from urllib.parse import urlsplit

import idna

from phishguard_vn.url_parser import SCHEME_RE, ParsedURL, parse_url

MAX_URL_LENGTH = 4096
_AUTHORITY = re.compile(r"(\[[0-9a-fA-F:.]+\]|[^:\[\]]+)(?::([0-9]{1,5}))?")
_DNS_LABEL = re.compile(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?")
_NUMERIC_END = re.compile(r"(?:[0-9]+|0x[0-9a-f]*)")
_AMBIGUOUS_HOST_CHARS = re.compile("[\u034f\u180b-\u180f\u3002\ufe00-\ufe0f\uff0e\uff61\U000e0100-\U000e01ef]")


def parse_product_url(raw: str) -> ParsedURL:
    """Validate the submitted URL before any parser can rewrite its authority."""
    def reject(reason: str) -> ParsedURL:
        return ParsedURL(raw, error_reason=reason)

    if not raw:
        return reject("empty_url")
    if len(raw) > MAX_URL_LENGTH:
        return reject("url_too_long")
    if "\\" in raw or any(ch.isspace() or unicodedata.category(ch) in {"Cc", "Cf", "Cs"}
                          for ch in raw):
        return reject("invalid_characters")

    scheme = SCHEME_RE.match(raw)
    if scheme and scheme[0].lower() not in {"http://", "https://"}:
        return reject("unsupported_scheme")
    prefix = scheme.end() if scheme else (2 if raw.startswith("//") else 0)
    authority = re.split(r"[/#?]", raw[prefix:], maxsplit=1)[0]
    if not authority or any(ch in authority for ch in "@%"):
        return reject("invalid_authority")
    match = _AUTHORITY.fullmatch(authority)
    if not match or (match[2] and int(match[2]) > 65535):
        return reject("invalid_port_or_hostname")
    host = match[1]
    if host.startswith("["):
        try:
            expected = ipaddress.IPv6Address(host[1:-1]).compressed
        except ValueError:
            return reject("invalid_hostname")
    else:
        if _AMBIGUOUS_HOST_CHARS.search(host):
            return reject("invalid_hostname")
        try:
            # Compare UTS #46 with the form that the locked parser uses. A
            # mapping must preserve label boundaries. Reject malformed A-labels.
            ascii_host = host.lower() if host.isascii() else idna.encode(host, uts46=True).decode()
            if ascii_host.count(".") != host.count("."):
                return reject("invalid_hostname")
            labels = ascii_host.split(".")
            if len(ascii_host) > 253 or not all(_DNS_LABEL.fullmatch(label) for label in labels):
                return reject("invalid_hostname")
            for label in labels:
                if label.startswith("xn--"):
                    idna.ulabel(label)
                elif label[2:4] == "--":
                    return reject("invalid_hostname")
        except idna.IDNAError:
            return reject("invalid_hostname")
        if _NUMERIC_END.fullmatch(labels[-1]):
            if host != ascii_host:
                return reject("invalid_hostname")
            try:
                expected = str(ipaddress.IPv4Address(ascii_host))
            except ValueError:
                return reject("invalid_hostname")
        elif len(labels) < 2:
            return reject("invalid_hostname")
        else:
            expected = ascii_host

    parsed = parse_url(raw)
    if parsed.hostname != expected:
        return reject("invalid_hostname")
    return parsed


def product_split(raw: str):
    """Split a validated URL using the same explicit assumption for a bare host."""
    if SCHEME_RE.match(raw):
        return urlsplit(raw)
    return urlsplit("http:" + raw if raw.startswith("//") else "http://" + raw)
