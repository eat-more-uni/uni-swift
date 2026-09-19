import os
from typing import Annotated, Any

from fastapi import APIRouter, Depends
from supabase import Client, create_client

from .deps import SUPABASE_URL, current_user

router = APIRouter(prefix="/v1")
Authenticated = Annotated[tuple[Client, str], Depends(current_user)]
SUPABASE_SECRET_KEY = os.environ["SUPABASE_SECRET_KEY"]


def _cover_paths(bucket: Any, user_id: str) -> list[str]:
    paths: list[str] = []
    folders = [user_id]

    while folders:
        folder = folders.pop()
        offset = 0
        while True:
            entries = bucket.list(folder, {"limit": 100, "offset": offset})
            for entry in entries:
                path = f"{folder}/{entry['name']}"
                if entry.get("id"):
                    paths.append(path)
                else:
                    folders.append(path)

            if len(entries) < 100:
                break
            offset += 100

    return paths


@router.delete("/account")
def delete_account(authenticated: Authenticated) -> dict[str, bool]:
    _, user_id = authenticated
    admin = create_client(SUPABASE_URL, SUPABASE_SECRET_KEY)
    bucket = admin.storage.from_("recipe-covers")
    paths = _cover_paths(bucket, user_id)

    for start in range(0, len(paths), 100):
        bucket.remove(paths[start : start + 100])

    admin.auth.admin.delete_user(user_id)
    return {"deleted": True}
