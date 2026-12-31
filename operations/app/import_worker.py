import logging
import os
import threading
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from typing import Any

from supabase import Client

from .social_import import SocialImportError, import_post_caption
from .social_post import CaptionImportError, caption_source

logger = logging.getLogger(__name__)

MAX_ATTEMPTS = 3
LEASE_SECONDS = 120
RETRY_DELAYS_SECONDS = (30, 120)
CONCURRENCY = 2
POLL_SECONDS = 5.0
TRANSIENT_CODES = frozenset({
    "timeout", "post_unavailable", "screening_unavailable", "upstream_error", "internal_error",
})


def job_result(recipe: dict[str, Any]) -> dict[str, Any]:
    body = {key: value for key, value in recipe.items() if key != "warnings"}
    return {
        "recipe": body,
        "sources": [{"kind": "caption", "url": recipe["source_url"]}] if recipe.get("source_url") else [],
        "warnings": list(recipe.get("warnings", [])),
        "coverage": {"caption": True},
    }


class ImportJobWorker:
    def __init__(
        self,
        admin: Callable[[], Client],
        model_client: Callable[[], Any | None],
        extract: Callable[..., dict[str, Any]] = import_post_caption,
        concurrency: int = CONCURRENCY,
    ) -> None:
        self.admin = admin
        self.model_client = model_client
        self.extract = extract
        self.concurrency = concurrency
        self.wake = threading.Event()
        self.stopped = threading.Event()
        self.thread: threading.Thread | None = None

    def run_once(self) -> int:
        if os.getenv("SOCIAL_EGRESS_VERIFIED") != "1":
            return 0
        client = self.admin()
        leased = client.rpc("import_jobs_lease", {
            "p_limit": self.concurrency,
            "p_lease_seconds": LEASE_SECONDS,
            "p_max_attempts": MAX_ATTEMPTS,
        }).execute().data or []
        if not leased:
            return 0
        with ThreadPoolExecutor(max_workers=self.concurrency) as pool:
            list(pool.map(lambda item: self.process(client, item), leased))
        return len(leased)

    def process(self, client: Client, leased: dict[str, Any]) -> None:
        job_id = leased["job"]["id"]
        attempt = leased["attempt"]
        code: str | None = None
        try:
            source = caption_source(leased["source_url"])
            if source is None:
                raise CaptionImportError("invalid_url", "Enter a direct public post URL.")
            recipe = self.extract(source, self.model_client)
        except (CaptionImportError, SocialImportError) as error:
            code = error.code
        except Exception:
            code = "internal_error"
        try:
            if code is None:
                client.rpc("import_job_complete", {"p_id": job_id, "p_result": job_result(recipe)}).execute()
            elif code in TRANSIENT_CODES and attempt < MAX_ATTEMPTS:
                delay = RETRY_DELAYS_SECONDS[min(attempt - 1, len(RETRY_DELAYS_SECONDS) - 1)]
                client.rpc("import_job_defer", {"p_id": job_id, "p_delay_seconds": delay}).execute()
            else:
                client.rpc("import_job_fail", {"p_id": job_id, "p_error_code": code[:64]}).execute()
        except Exception:
            logger.warning("import_job id=%s event=record_failed attempt=%d", job_id, attempt)
            return
        logger.info("import_job id=%s event=processed attempt=%d outcome=%s", job_id, attempt, code or "ready")

    def start(self) -> None:
        self.thread = threading.Thread(target=self.loop, name="import-job-worker", daemon=True)
        self.thread.start()

    def stop(self) -> None:
        self.stopped.set()
        self.wake.set()
        if self.thread is not None:
            self.thread.join(timeout=30)

    def loop(self) -> None:
        while not self.stopped.is_set():
            try:
                busy = self.run_once()
            except Exception:
                logger.warning("import_job event=poll_failed")
                busy = 0
            if not busy:
                self.wake.wait(POLL_SECONDS)
                self.wake.clear()
