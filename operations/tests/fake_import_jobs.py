from copy import deepcopy
from typing import Any
from uuid import uuid4

from postgrest.exceptions import APIError

from tests.fake_supabase import Response

OPEN = ("queued", "running")


class Clock:
    def __init__(self) -> None:
        self.now = 1_000.0


class FakeImportJobs:
    def __init__(self, clock: Clock, user_id: str = "user-a") -> None:
        self.clock = clock
        self.user_id = user_id
        self.jobs: dict[str, dict[str, Any]] = {}
        self.inputs: dict[str, dict[str, Any]] = {}
        self.events: dict[str, dict[str, Any]] = {}
        self.calls: list[str] = []
        self.after_lease: Any = None

    def rpc(self, name: str, params: dict[str, Any]) -> "Call":
        self.calls.append(name)
        return Call(self, name, params)

    def view(self, job: dict[str, Any]) -> dict[str, Any]:
        stamp = "2026-12-25T00:00:00+00:00"
        return {
            "id": job["id"], "state": job["state"], "source_kind": job["source_kind"],
            "created_at": stamp, "updated_at": stamp, "ready_at": stamp if job["result"] else None,
            "expires_at": None, "saved_at": stamp if job["state"] == "saved" else None,
            "saved_recipe_id": job["saved_recipe_id"], "error_code": job["error_code"],
            "result": deepcopy(job["result"]),
        }

    def finish_input(self, job: dict[str, Any]) -> None:
        if job["state"] not in OPEN:
            self.inputs.pop(job["id"], None)

    def reject(self, code: str) -> None:
        raise APIError({"code": code, "message": "rejected"})

    def execute(self, name: str, p: dict[str, Any]) -> Any:
        if name == "import_job_submit_url":
            key = (self.user_id, p["p_idempotency_key"])
            existing = next((j for j in self.jobs.values() if (j["user_id"], j["key"]) == key), None)
            if existing:
                stored = self.inputs.get(existing["id"])
                if existing["source_kind"] != p["p_source_kind"] or (stored and stored["url"] != p["p_source_url"]):
                    self.reject("22023")
                return self.view(existing)
            job = {
                "id": str(uuid4()), "user_id": self.user_id, "key": p["p_idempotency_key"],
                "source_kind": p["p_source_kind"], "state": "queued", "result": None,
                "error_code": None, "saved_recipe_id": None,
            }
            self.jobs[job["id"]] = job
            self.inputs[job["id"]] = {"url": p["p_source_url"], "attempts": 0, "next": self.clock.now, "lease": None}
            return self.view(job)
        if name == "import_jobs_lease":
            leased = []
            for job_id, item in list(self.inputs.items()):
                job = self.jobs[job_id]
                due = (job["state"] == "queued" and item["next"] <= self.clock.now) or (
                    job["state"] == "running" and item["lease"] <= self.clock.now
                )
                if not due or len(leased) >= p["p_limit"]:
                    continue
                if item["attempts"] >= p["p_max_attempts"]:
                    job.update(state="failed", error_code="attempts_exhausted")
                    self.finish_input(job)
                    continue
                job["state"] = "running"
                item["attempts"] += 1
                item["lease"] = self.clock.now + p["p_lease_seconds"]
                leased.append({
                    "job": self.view(job), "user_id": job["user_id"],
                    "source_url": item["url"], "attempt": item["attempts"],
                })
            if self.after_lease:
                self.after_lease()
            return leased
        job = self.jobs.get(p.get("p_id"))
        if job is None or job["user_id"] != self.user_id and name in {
            "import_job_get", "import_job_cancel", "import_job_save",
        }:
            return None
        if name == "import_job_get":
            return self.view(job)
        if name == "import_job_cancel":
            if job["state"] == "saved":
                self.reject("23514")
            if job["state"] in (*OPEN, "ready"):
                job.update(state="cancelled", result=None)
                self.finish_input(job)
            return self.view(job)
        if name == "import_job_save":
            if job["state"] == "saved" and job["saved_recipe_id"] == p["p_recipe_id"]:
                return self.view(job)
            if job["state"] != "ready":
                self.reject("23514")
            job.update(state="saved", result=None, saved_recipe_id=p["p_recipe_id"])
            return self.view(job)
        if name == "import_job_complete":
            if job["state"] == "running":
                job.update(state="ready", result=deepcopy(p["p_result"]))
                self.events.setdefault(job["id"], {"kind": "ready", "delivered": False})
                self.finish_input(job)
            elif job["state"] not in ("cancelled", "expired", "ready", "saved"):
                self.reject("23514")
            return self.view(job)
        if name == "import_job_defer":
            if job["state"] == "running":
                job["state"] = "queued"
                self.inputs[job["id"]].update(next=self.clock.now + p["p_delay_seconds"], lease=None)
            return self.view(job)
        if name == "import_job_fail":
            if job["state"] in OPEN:
                job.update(state="failed", error_code=p["p_error_code"])
                self.finish_input(job)
            return self.view(job)
        raise AssertionError(name)


class Call:
    def __init__(self, client: FakeImportJobs, name: str, params: dict[str, Any]) -> None:
        self.client = client
        self.name = name
        self.params = params

    def execute(self) -> Response:
        return Response(self.client.execute(self.name, self.params))
