"""Transport hardening: same-origin CORS, security headers, no stale Server banner.

Implemented as pure ASGI middleware so audio StreamingResponses are never
buffered or wrapped by BaseHTTPMiddleware.
"""

from __future__ import annotations

from urllib.parse import urlsplit

from .config import ALLOWED_ORIGINS

_security_headers = [
    (b"x-content-type-options", b"nosniff"),
    (b"x-frame-options", b"DENY"),
    (b"referrer-policy", b"no-referrer"),
    (b"permissions-policy", b"camera=(), microphone=(), geolocation=(), payment=()"),
    (b"cross-origin-opener-policy", b"same-origin"),
    (b"cross-origin-resource-policy", b"same-site"),
    (b"x-permitted-cross-domain-policies", b"none"),
]
_strip = {b"server", b"x-powered-by"}
_cors_expose = b"Content-Range, ETag, Content-Disposition"
_cors_methods = b"GET, HEAD, POST, PATCH, PUT, DELETE, OPTIONS"
_cors_headers = b"Authorization, Content-Type, If-None-Match, Range, X-Requested-With"


class SecurityMiddleware:
    def __init__(self, app):
        self.app = app

    @staticmethod
    def _allowed(origin: str, headers: dict[bytes, bytes]) -> bool:
        if origin in ALLOWED_ORIGINS:
            return True
        parsed = urlsplit(origin)
        if parsed.scheme not in {"http", "https"} or not parsed.hostname:
            return False
        raw_host = headers.get(b"x-forwarded-host") or headers.get(b"host") or b""
        host = raw_host.decode("latin-1").split(",")[0].strip().lower()
        return parsed.netloc.lower() == host

    @staticmethod
    def _extra_headers(
        request_headers: dict[bytes, bytes],
        response_headers: dict[bytes, bytes],
        allow: str | None,
        scope: dict,
    ) -> list[tuple[bytes, bytes]]:
        extra: list[tuple[bytes, bytes]] = []
        raw_proto = request_headers.get(b"x-forwarded-proto") or str(
            scope.get("scheme", "")
        ).encode()
        proto = raw_proto.decode("latin-1").split(",")[0].strip().lower()
        if proto == "https":
            extra.append(
                (b"strict-transport-security", b"max-age=31536000; includeSubDomains")
            )

        path = scope.get("path", "")
        if not any(k == b"cache-control" for k in response_headers) and (
            path.startswith("/api/") or path.startswith("/portal/")
        ):
            extra.append((b"cache-control", b"no-store"))

        if allow:
            extra.extend(
                [
                    (b"access-control-allow-origin", allow.encode("latin-1")),
                    (b"access-control-expose-headers", _cors_expose),
                    (b"vary", b"Origin"),
                ]
            )
        return extra

    async def __call__(self, scope, receive, send):
        if scope.get("type") != "http":
            await self.app(scope, receive, send)
            return

        headers = {k.lower(): v for k, v in scope.get("headers", [])}
        raw_origin = headers.get(b"origin", b"").decode("latin-1").strip()
        origin = raw_origin.rstrip("/")
        allow = origin if origin and self._allowed(origin, headers) else None

        # A browser that declares a foreign origin never reaches our routes.
        if origin and not allow:
            response_headers = self._extra_headers(headers, {}, None, scope)
            response_headers.extend(_security_headers)
            response_headers.append((b"content-type", b"application/json"))
            await send(
                {
                    "type": "http.response.start",
                    "status": 403,
                    "headers": response_headers,
                }
            )
            await send(
                {
                    "type": "http.response.body",
                    "body": b'{"detail":"Origin not allowed"}',
                }
            )
            return

        # Answer preflight here so only allowlisted origins get CORS headers.
        if scope.get("method") == "OPTIONS" and b"access-control-request-method" in headers:
            response_headers = self._extra_headers(headers, {}, allow, scope)
            response_headers.extend(
                [
                    (b"access-control-allow-methods", _cors_methods),
                    (b"access-control-allow-headers", _cors_headers),
                    (b"access-control-max-age", b"600"),
                ]
            )
            response_headers.extend(_security_headers)
            await send(
                {
                    "type": "http.response.start",
                    "status": 204,
                    "headers": response_headers,
                }
            )
            await send({"type": "http.response.body", "body": b""})
            return

        async def send_wrapper(message):
            if message["type"] == "http.response.start":
                kept = [
                    (k.lower(), v)
                    for k, v in message.get("headers", [])
                    if k.lower() not in _strip
                    and k.lower() not in {h[0] for h in _security_headers}
                ]
                kept.extend(
                    self._extra_headers(headers, dict(kept), allow, scope)
                )
                kept.extend(_security_headers)
                message["headers"] = kept
            await send(message)

        await self.app(scope, receive, send_wrapper)
