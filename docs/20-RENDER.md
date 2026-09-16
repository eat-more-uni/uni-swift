# Deploy the FastAPI service to Render

Use this guide after Phase 5 and whenever the backend deployment settings change.

## Prerequisites

- A Render account connected to GitHub.
- The Phase 5 commit pushed to the branch Render will deploy.
- The Supabase project URL, publishable key, and secret key.

Render cannot deploy a commit that exists only on your machine. For production,
merge the backend commit into `main` before creating the service.

## Create the web service

1. In Render, select **New > Web Service**.
2. Connect the `eat-more-uni/uni-swift` GitHub repository.
3. Enter these settings:

   | Setting | Value |
   |---|---|
   | Runtime | Python 3 |
   | Branch | `main` |
   | Root Directory | `operations` |
   | Build Command | `pip install -r requirements.txt` |
   | Start Command | `uvicorn app.main:app --host 0.0.0.0 --port $PORT` |
   | Auto-Deploy | On Commit |

The root directory makes Render run both commands from `operations/`. It also
prevents iOS-only changes from redeploying the backend.

References:

- https://render.com/docs/deploy-fastapi
- https://render.com/docs/monorepo-support

## Add environment variables

Open the service's **Environment** page and add:

```text
SUPABASE_URL=https://<project-ref>.supabase.co
SUPABASE_PUBLISHABLE_KEY=sb_publishable_...
SUPABASE_SECRET_KEY=sb_secret_...
PYTHON_VERSION=3.14.6
```

Enter the real values in Render. Do not commit them or upload
`operations/.env`. The secret key belongs only in backend configuration.

Reference: https://render.com/docs/configure-environment-variables

## Configure health checks

Leave **Health Check Path** unset for now. `/v1/health` requires a user access
token, but Render's probe does not send one. Render will use its default TCP
health check instead.

Reference: https://render.com/docs/health-checks

## Deploy

Select **Deploy Web Service** and watch the deploy log. A successful deploy:

1. Installs `operations/requirements.txt`.
2. Starts Uvicorn without an import or configuration error.
3. Binds to Render's `$PORT`.
4. Reports the service as live at its `onrender.com` URL.

## Check the deployed service

Run:

```bash
BASE=https://<service-name>.onrender.com
TOKEN='your-access-token'

curl -i "$BASE/v1/health" \
  -H "Authorization: Bearer $TOKEN"

curl -i "$BASE/v1/health" \
  -H "Authorization: Bearer garbage"
```

Pass:

- The first call returns `200` with the signed-in user's ID.
- The returned ID matches the Supabase dashboard.
- The second call returns `401` with `{"detail":"invalid token"}`.

If the deploy fails with a missing environment variable, add that exact name on
Render's Environment page and redeploy. Do not replace a missing value with a
placeholder.

## Carry forward

```text
API_BASE_URL_DEPLOYED=https://<service-name>.onrender.com
RENDER_BRANCH=main
RENDER_DEPLOY=pass/fail
```
