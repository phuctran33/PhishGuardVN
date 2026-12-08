"""Serve the compiled Web demo and released Teacher on one origin."""
import json
from pathlib import Path

from fastapi.staticfiles import StaticFiles
from starlette.exceptions import HTTPException

from phishguard_vn.api import app

WEB = Path(__file__).resolve().parents[1] / "apps/web/build/web"
HEADERS = json.loads(Path(__file__).with_name("vercel-output.json").read_text(encoding="utf-8"))["routes"][0]["headers"]
HEADERS["Content-Security-Policy"] = HEADERS["Content-Security-Policy"].replace(
    " https://phishguardvn-api.onrender.com", ""
)
if not all((WEB / name).is_file() for name in ("index.html", "flutter_bootstrap.js", "main.dart.js")):
    raise RuntimeError("The compiled Flutter Web demo is incomplete")


class DemoStaticFiles(StaticFiles):
    async def get_response(self, path, scope):
        # Preserve the API's 404 for unimplemented POST routes.
        if scope["method"] not in {"GET", "HEAD"}:
            raise HTTPException(status_code=404)
        response = await super().get_response(path, scope)
        response.headers.update(HEADERS)
        return response


app.mount("/", DemoStaticFiles(directory=WEB, html=True), name="web")
