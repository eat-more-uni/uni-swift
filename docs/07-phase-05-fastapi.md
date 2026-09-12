# Phase 5 — FastAPI skeleton

**Goal:** a running service that can verify my access token and tell me who I am.

**Prerequisites:** carry-forward from phase 4 — project URL, publishable key, my user ID.

---

## What you build

`operations/app/main.py`, `operations/app/deps.py`, `requirements.txt`, and a single `GET /v1/health` that echoes the authenticated user's ID.

### Acting as the user

The entire write path runs under the caller's own credentials, so RLS stays authoritative and no ownership check is ever hand-written:

```python
# app/deps.py
from supabase import create_client, Client
from fastapi import Header, HTTPException

def current_user(authorization: str = Header(...)) -> tuple[Client, str]:
    token = authorization.removeprefix("Bearer ").strip()
    sb = create_client(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY)
    sb.postgrest.auth(token)          # every query now runs as this user
    try:
        user = sb.auth.get_user(token).user
    except Exception:
        raise HTTPException(401, "invalid token")
    return sb, user.id
```

Let Supabase verify the JWT. Do not hand-parse or hand-verify tokens. Reference: https://github.com/supabase/supabase-py

The service-role key is loaded from the environment but used in exactly one place in the whole project — account deletion, phase 13. Nothing else touches it.

On the Swift side, add a note (don't build it yet) that `APIClient` will read `supabase.auth.session.accessToken` and send it as a bearer token.

---

## 🛑 STOP — environment and run

Tell me to:

1. Create `operations/.env` with `SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `SUPABASE_SERVICE_ROLE_KEY`. I'll paste the service-role key myself — don't ask for it in chat.
2. Confirm `.env` is in `.gitignore`.
3. `pip install -r requirements.txt`
4. `uvicorn app.main:app --reload`

Also tell me how to print my current access token from the running app so I can use it in `curl` — a temporary debug button or a `print` in the auth listener is fine.

Ask me back for:

- The local base URL
- My access token (or confirmation I have it)

---

## ✅ CHECKPOINT 5

*What I run:*

```bash
curl -i $BASE/v1/health -H "Authorization: Bearer $TOKEN"
curl -i $BASE/v1/health -H "Authorization: Bearer garbage"
```

*Pass:*
- First call: `200`, and the user ID it returns matches `MY_USER_ID` from phase 3's carry-forward and the dashboard Users table.
- Second call: `401`. Not `500`, not a stack trace.

*Likely failure:* a `500` on the bad token means the exception in `current_user` isn't being caught and converted.

---

## Carry-forward block

```
API_BASE_URL_LOCAL=
API_BASE_URL_DEPLOYED=
HEALTH_CHECK=pass/fail
PYTHON_VERSION=
COMMIT=
```
