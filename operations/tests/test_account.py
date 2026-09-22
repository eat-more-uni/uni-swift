from typing import Any

import pytest

from app import account


class Bucket:
    def __init__(
        self,
        listings: dict[str, list[dict[str, Any]]],
        events: list[object],
        remove_error: Exception | None = None,
    ) -> None:
        self.listings = listings
        self.events = events
        self.remove_error = remove_error

    def list(self, path: str, options: dict[str, Any]) -> list[dict[str, Any]]:
        self.events.append(("list", path, options["offset"]))
        start = options["offset"]
        return self.listings.get(path, [])[start : start + options["limit"]]

    def remove(self, paths: list[str]) -> None:
        self.events.append(("remove", paths))
        if self.remove_error:
            raise self.remove_error


class Storage:
    def __init__(self, bucket: Bucket) -> None:
        self.bucket = bucket

    def from_(self, name: str) -> Bucket:
        assert name == "recipe-covers"
        return self.bucket


class Admin:
    def __init__(self, events: list[object]) -> None:
        self.events = events

    def delete_user(self, user_id: str) -> None:
        self.events.append(("delete_user", user_id))


class AdminClient:
    def __init__(self, bucket: Bucket, events: list[object]) -> None:
        self.storage = Storage(bucket)
        self.auth = type("Auth", (), {"admin": Admin(events)})()


def test_deletes_every_cover_before_auth_user(monkeypatch: pytest.MonkeyPatch) -> None:
    events: list[object] = []
    bucket = Bucket(
        {
            "user-id": [
                {"id": None, "name": "recipe-one"},
                {"id": None, "name": "recipe-two"},
            ],
            "user-id/recipe-one": [{"id": "cover-one", "name": "cover.jpg"}],
            "user-id/recipe-two": [{"id": "cover-two", "name": "cover.jpg"}],
        },
        events,
    )
    monkeypatch.setattr(account, "create_client", lambda *_: AdminClient(bucket, events))

    response = account.delete_account((object(), "user-id"))

    assert response == {"deleted": True}
    removed = next(event[1] for event in events if event[0] == "remove")
    assert set(removed) == {
        "user-id/recipe-one/cover.jpg",
        "user-id/recipe-two/cover.jpg",
    }
    assert events[-1] == ("delete_user", "user-id")


def test_storage_failure_preserves_auth_user(monkeypatch: pytest.MonkeyPatch) -> None:
    events: list[object] = []
    bucket = Bucket(
        {"user-id": [{"id": "cover", "name": "cover.jpg"}]},
        events,
        remove_error=RuntimeError("storage unavailable"),
    )
    monkeypatch.setattr(account, "create_client", lambda *_: AdminClient(bucket, events))

    with pytest.raises(RuntimeError, match="storage unavailable"):
        account.delete_account((object(), "user-id"))

    assert not any(event[0] == "delete_user" for event in events)
