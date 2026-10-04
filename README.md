# Uni

Uni is a native iOS recipe app built with SwiftUI, Supabase, and a small
FastAPI service.

The iOS app reads directly from Supabase through PostgREST. Recipe writes
that span multiple tables go through the FastAPI service.

## Repository layout

- `Uni/`: Xcode project and Swift source
- `operations/`: FastAPI service
- `supabase/`: database migrations and tests
- `docs/`: one doc per remaining stage, plus `01-STATUS.md` for what is built.
  Start at `docs/00-README.md`
- `docs/archive/`: the phase docs that built the app, including the
  architecture rules in `01-CONTEXT.md` and the schema limits in
  `19-LIMITATIONS.md`

Copy `Uni/Secrets.xcconfig.example` to `Uni/Secrets.xcconfig`, add the project
URL and publishable key, and assign it to the app target's build
configurations. The local secrets file is ignored by Git.

## Worktrees

Keep ignored local configuration in the main checkout, then install the
repository's shared Git hook once:

```sh
./scripts/install-worktree-hooks
```

When Git creates or checks out a worktree, the hook links these files from the
main checkout when they exist:

- `Uni/Secrets.xcconfig`
- `operations/.env`

The hook never replaces an existing file. Run `./scripts/worktree-sync-links`
from any checkout to create or repair the links in every worktree.

## Local backend

Start Supabase and the FastAPI service from any checkout or worktree:

```sh
./scripts/run-backend
```

The script starts the Docker-based Supabase stack, applies pending local
migrations, and launches FastAPI with the local Supabase credentials. It also
writes the ignored `Uni/Local.xcconfig` file used by Debug simulator builds.

Debug simulator builds use local Supabase and FastAPI. Physical-device and
archive builds use the remote values from `Uni/Secrets.xcconfig`. The simulator
login screen has a local-only sign-in button backed by Supabase anonymous auth.

The script keeps one Python virtual environment in the main checkout and
reuses it across worktrees. It installs packages on the first run and whenever
`operations/requirements.txt` changes. FastAPI runs the `operations/` code
from the worktree where you invoked the script.
