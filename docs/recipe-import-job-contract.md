# Recipe import job contract (B1 → B2)

Storage is `uni_import_private.import_jobs`; no role can read or write it directly. Everything goes through `security definer` RPCs. Jobs are private to `auth.uid()`.

## States

| State | Meaning | Leaves to |
|---|---|---|
| `queued` | accepted, durable | `running`, `failed`, `cancelled` |
| `running` | claimed by a worker | `queued` (retry), `ready`, `failed`, `cancelled` |
| `ready` | result available; `expires_at = ready_at + 7 days` | `saved`, `cancelled`, `expired` |
| `saved`, `failed`, `cancelled`, `expired` | terminal | none |

A trigger rejects every other transition and any change to `user_id`, `idempotency_key` or `source_kind`. A `ready` job past `expires_at` reads as `expired` and its result is cleared on the next read or `import_jobs_expire()` sweep. Saved recipes are never touched by expiry.

## Read shape

Every RPC returns this jsonb (or null when the job is not the caller's):

```json
{"id": "uuid", "state": "queued", "source_kind": "share|url|text|media",
 "created_at": "ts", "updated_at": "ts", "ready_at": null, "expires_at": null,
 "saved_at": null, "saved_recipe_id": null, "error_code": null, "result": null}
```

`result` is non-null only while `ready`; allowed keys are `recipe`, `sources`, `warnings`, `coverage`. Raw captions, transcripts, OCR text and media are rejected by the table check.

## RPCs

Authenticated (the caller's own jobs):

- `import_job_submit(idempotency_key, source_kind)` returns the existing job for the same key in the same account; the same key with a different `source_kind` raises `22023`. Keys are 1–128 characters; other accounts' keys never collide.
- `import_job_get(id)`, `import_jobs_list(limit default 50, max 100)`
- `import_job_cancel(id)`: allowed from `queued`, `running`, `ready`; idempotent when cancelled; raises `23514` from `saved`.
- `import_job_save(id, recipe_id)`: only from `ready`, only into the caller's own recipe; repeating the same save is a no-op; raises `23514` from `cancelled`/`expired`.

Service role (worker):

- `import_job_claim(id)`, `import_job_requeue(id)`, `import_job_complete(id, result)`, `import_job_fail(id, error_code)`, `import_jobs_expire()`.
- A completion or failure that arrives after cancel, expiry or an earlier result returns the current job unchanged (late results are suppressed); `complete` before `claim` raises `23514`.

## B2: API and worker

Accepted source kinds are `share` and `url`, for public Instagram and TikTok post links only. Text and media jobs arrive in later cards. Nothing is accepted while `SOCIAL_EGRESS_VERIFIED` is not `1`.

### HTTP (authenticated, `/v1/import/jobs`)

| Request | Result |
|---|---|
| `POST` `{idempotency_key, source_kind, url}` | `202` with the job. Returned only after the job and its input are stored. The same key and post returns the same job; the same key with another post or kind is `409 idempotency_conflict`. |
| `GET /{id}`, `GET ?limit=` | The job in the read shape above (`404 job_not_found` for another account's job). |
| `POST /{id}/cancel` | The job; `409 invalid_state` once saved. |
| `POST /{id}/save` `{recipe_id}` | The job as `saved`. Repeating the same save returns the same job. |

`state`, `source_kind` and `result` are typed (`ImportJob`, `ImportJobResult` in `operations/app/import_jobs.py`).

### Worker

`operations/app/import_worker.py` runs inside the API process when `IMPORT_JOBS_WORKER=1`; it is independent of the submitting request. Each poll leases at most two jobs (`import_jobs_lease`, 120 s lease) and runs the existing caption extractor. Jobs whose lease lapses (crash, restart) are leased again. Attempts are capped at three: transient codes (`timeout`, `post_unavailable`, `screening_unavailable`, `upstream_error`, `internal_error`) wait 30 s then 120 s; everything else fails at once with its code, and an exhausted job fails with `attempts_exhausted`. A result that arrives after cancel or expiry changes nothing.

The source URL is kept only in `import_job_inputs` while the job is queued or running and is deleted when it leaves those states. Logs carry job id, attempt and outcome code only.

### Ready event (for B3/B4)

Completing a job inserts one `import_job_events` row (`kind = 'ready'`, keyed by job id, so duplicates are impossible). Service role reads undelivered events of still-ready jobs with `import_job_ready_events(limit)` and acknowledges with `import_job_event_delivered(job_id)`, which returns true once.
