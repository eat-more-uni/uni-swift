# ADR 0001: Store instruction annotations as structured objects

Status: accepted

Instruction text stays plain text. Ingredient and timer annotations are separate structured objects linked to stable instruction and recipe ingredient IDs; inline styling is only a rendering of those objects.

This keeps links valid when an ingredient is renamed or reordered and avoids making a Cooklang-style syntax part of Uni's storage format. It requires stable child IDs, explicit range maintenance while text changes, and server validation of every annotation before a recipe save.
