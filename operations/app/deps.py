import os
from pathlib import Path
from typing import Annotated

from dotenv import load_dotenv
from fastapi import Header, HTTPException, status
from supabase import Client, create_client

load_dotenv(Path(__file__).parent.parent / ".env")

SUPABASE_URL = os.environ["SUPABASE_URL"]
SUPABASE_PUBLISHABLE_KEY = os.environ["SUPABASE_PUBLISHABLE_KEY"]
SUPABASE_SECRET_KEY = os.environ["SUPABASE_SECRET_KEY"]


def current_user(
    authorization: Annotated[str | None, Header()] = None,
) -> tuple[Client, str]:
    if authorization is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "missing bearer token")

    scheme, separator, token = authorization.partition(" ")
    token = token.strip()
    if scheme.lower() != "bearer" or not separator or not token:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "invalid token")

    supabase = create_client(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY)
    supabase.postgrest.auth(token)

    try:
        user = supabase.auth.get_user(token).user
    except Exception:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "invalid token") from None

    if user is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "invalid token")

    return supabase, user.id
