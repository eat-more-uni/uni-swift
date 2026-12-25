import asyncio
import logging
from typing import Any

import pytest
from httpx import ASGITransport, AsyncClient, Response

from app.deps import current_user
from app.import_worker import MAX_ATTEMPTS, ImportJobWorker
from app.main import app
from app.social_import import SocialImportError

from tests.fake_import_jobs import Clock, FakeImportJobs

POST = "https://www.instagram.com/reel/Cabc123xyz/"
RAW_CAPTION = "SECRET-CAPTION-TEXT 2 eggs"


@pytest.fixture(autouse=True)
def egress(monkeypatch) -> None:
    monkeypatch.setenv("SOCIAL_EGRESS_VERIFIED", "1")


@pytest.fixture
def clock() -> Clock:
    return Clock()


@pytest.fixture
def store(clock: Clock) -> FakeImportJobs:
    return FakeImportJobs(clock)


def call(store: FakeImportJobs, method: str, path: str, body: dict[str, Any] | None = None) -> Response:
    app.dependency_overrides[current_user] = lambda: (store, store.user_id)

    async def request() -> Response:
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
            return await client.request(method, path, json=body)

    try:
        return asyncio.run(request())
    finally:
        app.dependency_overrides.clear()


def submit(store: FakeImportJobs, key: str = "share-1", url: str = POST) -> Response:
    return call(store, "POST", "/v1/import/jobs", {"idempotency_key": key, "source_kind": "share", "url": url})


def worker(store: FakeImportJobs, extract) -> ImportJobWorker:
    return ImportJobWorker(lambda: store, lambda: None, extract)


def recipe(**extra: Any) -> dict[str, Any]:
    return {
        "source_url": POST, "title": "Eggs", "ingredients": [{"text": "2 eggs"}],
        "instructions": ["Cook."], "warnings": ["missing_yield"], **extra,
    }


def test_acceptance_returns_stable_job_id_and_repeat_does_not_duplicate(store: FakeImportJobs) -> None:
    first = submit(store)
    repeat = submit(store)

    assert first.status_code == repeat.status_code == 202
    assert first.json()["state"] == "queued"
    assert first.json()["id"] == repeat.json()["id"]
    assert len(store.jobs) == 1
    assert len(store.inputs) == 1


def test_same_key_with_different_post_conflicts(store: FakeImportJobs) -> None:
    submit(store)
    other = submit(store, url="https://www.instagram.com/reel/Cdifferent99/")

    assert other.status_code == 409
    assert other.json()["code"] == "idempotency_conflict"
    assert len(store.jobs) == 1


def test_unsupported_url_or_disabled_egress_is_not_accepted(store: FakeImportJobs, monkeypatch) -> None:
    assert submit(store, url="https://example.com/recipe").status_code == 422
    monkeypatch.setenv("SOCIAL_EGRESS_VERIFIED", "0")
    assert submit(store).status_code == 422
    assert store.jobs == {}


def test_job_completes_without_the_caller_and_publishes_one_ready_event(store: FakeImportJobs) -> None:
    job_id = submit(store).json()["id"]
    runner = worker(store, lambda source, make_client: recipe())

    assert runner.run_once() == 1
    assert runner.run_once() == 0
    ready = call(store, "GET", f"/v1/import/jobs/{job_id}").json()

    assert ready["state"] == "ready"
    assert ready["result"]["recipe"]["title"] == "Eggs"
    assert "warnings" not in ready["result"]["recipe"]
    assert ready["result"]["warnings"] == ["missing_yield"]
    assert ready["result"]["sources"] == [{"kind": "caption", "url": POST}]
    store.execute("import_job_complete", {"p_id": job_id, "p_result": {"recipe": {}}})
    assert list(store.events) == [job_id]


def test_abandoned_running_job_is_recovered_after_lease_expiry(store: FakeImportJobs, clock: Clock) -> None:
    job_id = submit(store).json()["id"]
    crashed = worker(store, lambda source, make_client: (_ for _ in ()).throw(KeyboardInterrupt))
    with pytest.raises(KeyboardInterrupt):
        crashed.run_once()
    assert store.jobs[job_id]["state"] == "running"

    restarted = worker(store, lambda source, make_client: recipe())
    assert restarted.run_once() == 0
    clock.now += 121
    assert restarted.run_once() == 1
    assert store.jobs[job_id]["state"] == "ready"
    assert store.inputs == {}


def test_transient_failures_retry_with_backoff_then_fail_within_bound(store: FakeImportJobs, clock: Clock) -> None:
    job_id = submit(store).json()["id"]
    attempts = []

    def flaky(source, make_client):
        attempts.append(1)
        raise SocialImportError("timeout", "slow", 504)

    runner = worker(store, flaky)
    for _ in range(MAX_ATTEMPTS + 2):
        runner.run_once()
        clock.now += 300

    job = store.jobs[job_id]
    assert len(attempts) == MAX_ATTEMPTS
    assert job["state"] == "failed"
    assert job["error_code"] == "timeout"
    assert store.inputs == {}


def test_retry_waits_for_backoff(store: FakeImportJobs, clock: Clock) -> None:
    job_id = submit(store).json()["id"]
    outcomes = iter([SocialImportError("post_unavailable", "x"), recipe()])

    def extract(source, make_client):
        outcome = next(outcomes)
        if isinstance(outcome, Exception):
            raise outcome
        return outcome

    runner = worker(store, extract)
    assert runner.run_once() == 1
    assert store.jobs[job_id]["state"] == "queued"
    assert runner.run_once() == 0
    clock.now += 31
    assert runner.run_once() == 1
    assert store.jobs[job_id]["state"] == "ready"


def test_permanent_failure_is_not_retried(store: FakeImportJobs) -> None:
    job_id = submit(store).json()["id"]
    runner = worker(store, lambda s, m: (_ for _ in ()).throw(SocialImportError("no_recipe_found", "none")))

    runner.run_once()

    assert store.jobs[job_id]["state"] == "failed"
    assert store.jobs[job_id]["error_code"] == "no_recipe_found"


def test_late_result_after_cancel_is_suppressed(store: FakeImportJobs) -> None:
    job_id = submit(store).json()["id"]

    def extract(source, make_client):
        call(store, "POST", f"/v1/import/jobs/{job_id}/cancel")
        return recipe()

    worker(store, extract).run_once()
    final = call(store, "GET", f"/v1/import/jobs/{job_id}").json()

    assert final["state"] == "cancelled"
    assert final["result"] is None
    assert store.events == {}


def test_explicit_save_is_idempotent(store: FakeImportJobs) -> None:
    job_id = submit(store).json()["id"]
    worker(store, lambda s, m: recipe()).run_once()
    recipe_id = "11111111-1111-1111-1111-111111111111"
    path = f"/v1/import/jobs/{job_id}/save"

    first = call(store, "POST", path, {"recipe_id": recipe_id})
    second = call(store, "POST", path, {"recipe_id": recipe_id})
    other = call(store, "POST", path, {"recipe_id": "22222222-2222-2222-2222-222222222222"})

    assert first.json()["state"] == second.json()["state"] == "saved"
    assert second.json()["saved_recipe_id"] == recipe_id
    assert second.json()["result"] is None
    assert other.status_code == 409


def test_other_account_cannot_read_job(store: FakeImportJobs) -> None:
    job_id = submit(store).json()["id"]
    store.user_id = "user-b"

    assert call(store, "GET", f"/v1/import/jobs/{job_id}").status_code == 404


def test_worker_leases_no_more_than_its_concurrency(store: FakeImportJobs) -> None:
    for number in range(5):
        submit(store, key=f"k{number}")
    runner = worker(store, lambda s, m: recipe())

    assert runner.run_once() == runner.concurrency
    states = sorted(job["state"] for job in store.jobs.values())
    assert states.count("ready") == runner.concurrency
    assert states.count("queued") == 5 - runner.concurrency


def test_logs_never_contain_caption_text(store: FakeImportJobs, caplog) -> None:
    caplog.set_level(logging.DEBUG)
    submit(store)

    def extract(source, make_client):
        raise SocialImportError("no_recipe_found", RAW_CAPTION)

    worker(store, extract).run_once()

    assert caplog.records
    assert RAW_CAPTION not in caplog.text
    assert "SECRET" not in caplog.text
