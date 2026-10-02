"""An in-memory stand-in for the Supabase client, covering the query shapes
the recipe write path uses: select, eq, in_, delete, insert, update and
upsert on id. Rows are dicts. A select can embed child rows the way
PostgREST does, as in "*, ingredients:recipe_ingredients(*)", joined on
recipe_id."""

import re
from copy import deepcopy
from typing import Any
from uuid import uuid4


class Response:
    def __init__(self, data: list[dict[str, Any]]) -> None:
        self.data = data


class FakeSupabase:
    def __init__(self, tables: dict[str, list[dict[str, Any]]] | None = None) -> None:
        self.tables: dict[str, list[dict[str, Any]]] = {
            "recipes": [],
            "recipe_ingredients": [],
            "recipe_instructions": [],
        }
        self.tables.update(deepcopy(tables or {}))
        self.writes: list[tuple[str, str]] = []

    def table(self, name: str) -> "FakeQuery":
        return FakeQuery(self, name)

    def rows(self, table: str, **filters: Any) -> list[dict[str, Any]]:
        return [
            row for row in self.tables[table]
            if all(row.get(column) == value for column, value in filters.items())
        ]


class FakeQuery:
    def __init__(self, client: FakeSupabase, table: str) -> None:
        self.client = client
        self.table = table
        self.action = "select"
        self.values: Any = None
        self.filters: list[tuple[str, str, Any]] = []
        self.embeds: list[tuple[str, str]] = []

    def select(self, columns: str = "*") -> "FakeQuery":
        self.action = "select"
        self.embeds = re.findall(r"(\w+):(\w+)\(\*\)", columns)
        return self

    def insert(self, values: dict[str, Any] | list[dict[str, Any]]) -> "FakeQuery":
        self.action = "insert"
        self.values = values
        return self

    def upsert(self, values: list[dict[str, Any]], on_conflict: str = "id") -> "FakeQuery":
        assert on_conflict == "id"
        self.action = "upsert"
        self.values = values
        return self

    def update(self, values: dict[str, Any]) -> "FakeQuery":
        self.action = "update"
        self.values = values
        return self

    def delete(self) -> "FakeQuery":
        self.action = "delete"
        return self

    def eq(self, column: str, value: Any) -> "FakeQuery":
        self.filters.append(("eq", column, value))
        return self

    def in_(self, column: str, values: list[Any]) -> "FakeQuery":
        self.filters.append(("in", column, list(values)))
        return self

    def _matches(self, row: dict[str, Any]) -> bool:
        for operator, column, value in self.filters:
            if operator == "eq" and row.get(column) != value:
                return False
            if operator == "in" and row.get(column) not in value:
                return False
        return True

    def execute(self) -> Response:
        rows = self.client.tables[self.table]
        if self.action == "select":
            selected = deepcopy([row for row in rows if self._matches(row)])
            for row in selected:
                for alias, child_table in self.embeds:
                    row[alias] = self.client.rows(child_table, recipe_id=row["id"])
            return Response(selected)

        self.client.writes.append((self.action, self.table))
        if self.action == "delete":
            removed = [row for row in rows if self._matches(row)]
            self.client.tables[self.table] = [row for row in rows if not self._matches(row)]
            return Response(deepcopy(removed))
        if self.action == "update":
            changed = []
            for row in rows:
                if self._matches(row):
                    row.update(self.values)
                    changed.append(row)
            return Response(deepcopy(changed))
        if self.action == "insert":
            values = self.values if isinstance(self.values, list) else [self.values]
            inserted = [{"id": str(uuid4()), **deepcopy(value)} for value in values]
            rows.extend(inserted)
            return Response(deepcopy(inserted))
        # upsert on id
        for value in self.values:
            existing = next((row for row in rows if row["id"] == value["id"]), None)
            if existing is None:
                rows.append(deepcopy(value))
            else:
                existing.update(deepcopy(value))
        return Response(deepcopy(self.values))
