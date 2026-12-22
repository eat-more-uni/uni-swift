"""An in-memory stand-in for the Supabase client, covering the query shapes
the recipe write path uses: select, eq, in_, delete, insert, update and
upsert on id. Rows are dicts. A select can embed child rows the way
PostgREST does, as in "*, ingredients:recipe_ingredients(*)", nesting
included, joined on the foreign keys in `JOINS`."""

import re
from copy import deepcopy
from typing import Any
from uuid import uuid4


# (parent table, child table) -> the child's column holding the parent's id.
JOINS = {
    ("recipes", "recipe_ingredients"): "recipe_id",
    ("recipes", "recipe_instructions"): "recipe_id",
    ("recipes", "recipe_tags"): "recipe_id",
    ("recipe_instructions", "instruction_annotations"): "instruction_id",
}

Embed = tuple[str, str, list["Embed"]]


def parse_embeds(columns: str) -> list[Embed]:
    """The alias:table(...) embeds at the top level of a select string."""
    embeds: list[Embed] = []
    position = 0
    pattern = re.compile(r"(\w+):(\w+)\(")
    while match := pattern.search(columns, position):
        depth, end = 1, match.end()
        while depth:
            depth += {"(": 1, ")": -1}.get(columns[end], 0)
            end += 1
        embeds.append((match.group(1), match.group(2), parse_embeds(columns[match.end():end - 1])))
        position = end
    return embeds


class Response:
    def __init__(self, data: list[dict[str, Any]] | dict[str, Any]) -> None:
        self.data = data


class FakeSupabase:
    def __init__(self, tables: dict[str, list[dict[str, Any]]] | None = None) -> None:
        self.tables: dict[str, list[dict[str, Any]]] = {
            "recipes": [],
            "recipe_ingredients": [],
            "recipe_instructions": [],
            "recipe_tags": [],
            "instruction_annotations": [],
        }
        self.tables.update(deepcopy(tables or {}))
        self.writes: list[tuple[str, str]] = []
        self.save_requests: list[dict[str, Any]] = []
        self.user_id = "00000000-0000-0000-0000-0000000000aa"

    def rpc(self, name: str, params: dict[str, Any]) -> "FakeRecipeSave":
        assert name == "save_kitchen_recipe"
        self.save_requests.append(deepcopy(params))
        return FakeRecipeSave(self, params)

    def table(self, name: str) -> "FakeQuery":
        return FakeQuery(self, name)

    def rows(self, table: str, **filters: Any) -> list[dict[str, Any]]:
        return [
            row for row in self.tables[table]
            if all(row.get(column) == value for column, value in filters.items())
        ]

    def embed(self, table: str, rows: list[dict[str, Any]], embeds: list[Embed]) -> None:
        for row in rows:
            for alias, child_table, nested in embeds:
                children = deepcopy(self.rows(child_table, **{JOINS[(table, child_table)]: row["id"]}))
                self.embed(child_table, children, nested)
                row[alias] = children


class FakeRecipeSave:
    def __init__(self, client: FakeSupabase, params: dict[str, Any]) -> None:
        self.client = client
        self.params = params

    def execute(self) -> Response:
        payload = deepcopy(self.params["recipe"])
        ingredients = payload.pop("ingredients")
        instructions = payload.pop("instructions")
        tags = payload.pop("tags")
        annotations = [
            {**annotation, "instruction_id": step["id"]}
            for step in instructions for annotation in step.pop("annotations")
        ]
        recipe_id = self.params["target_id"]
        if recipe_id is None:
            recipe_id = str(uuid4())
            self.client.tables["recipes"].append({"id": recipe_id, "user_id": self.client.user_id, "version": 1} | payload)
        else:
            existing = self.client.rows("recipes", id=recipe_id, user_id=self.client.user_id)
            version = existing[0]["version"] if existing else None
            if version != self.params["expected_version"]:
                return Response({"current_version": version})
            existing[0].update(payload | {"version": version + 1})
        self.client.writes.append(("rpc", "save_kitchen_recipe"))
        replacement_rows: tuple[tuple[str, list[dict[str, Any]]], ...] = (
            ("recipe_ingredients", [{**row, "position": i} for i, row in enumerate(ingredients)]),
            ("recipe_instructions", [{**row, "position": i} for i, row in enumerate(instructions)]),
            ("recipe_tags", [{"name": tag} for tag in tags]),
            ("instruction_annotations", annotations),
        )
        for table, rows in replacement_rows:
            self.client.tables[table] = [row for row in self.client.tables[table] if row["recipe_id"] != recipe_id] + [
                {**row, "recipe_id": recipe_id, "user_id": self.client.user_id} for row in rows
            ]
        return Response({"id": recipe_id})


class FakeQuery:
    def __init__(self, client: FakeSupabase, table: str) -> None:
        self.client = client
        self.table = table
        self.action = "select"
        self.values: Any = None
        self.filters: list[tuple[str, str, Any]] = []
        self.embeds: list[Embed] = []

    def select(self, columns: str = "*") -> "FakeQuery":
        self.action = "select"
        self.embeds = parse_embeds(columns)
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
            self.client.embed(self.table, selected, self.embeds)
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
