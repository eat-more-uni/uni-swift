from typing import Annotated

from fastapi import Depends, FastAPI
from supabase import Client

from .deps import current_user

app = FastAPI()


@app.get("/v1/health")
def health(
    authenticated: Annotated[tuple[Client, str], Depends(current_user)],
) -> dict[str, str]:
    _, user_id = authenticated
    return {"user_id": user_id}
