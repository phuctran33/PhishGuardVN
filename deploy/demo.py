"""Serve the compiled Web demo and released Teacher on one origin."""
from pathlib import Path

from fastapi.staticfiles import StaticFiles
from starlette.exceptions import HTTPException

from phishguard_vn.api import app

WEB = Path(__file__).resolve().parents[1] / "apps/web/build/web"
if not all((WEB / name).is_file() for name in ("index.html", "flutter_bootstrap.js", "main.dart.js")):
    raise RuntimeError("The compiled Flutter Web demo is incomplete")


class DemoStaticFiles(StaticFiles):
    async def get_response(self, path, scope):
        # Preserve the API's 404 for unimplemented POST routes.
        if scope["method"] not in {"GET", "HEAD"}:
            raise HTTPException(status_code=404)
        return await super().get_response(path, scope)


app.mount("/", DemoStaticFiles(directory=WEB, html=True), name="web")
