# Uni domain glossary

**Draft recipe**: A saved recipe that may be incomplete. It appears in Drafts, not in the main recipe collection.
_Avoid_: Unpublished save

**Published recipe**: A recipe shown in the main recipe collection. Saving changes to it keeps it published unless the user explicitly chooses another status.
_Avoid_: Live recipe

**Recipe ingredient**: A structured ingredient entry owned by one recipe. It holds the ingredient name and the quantity shown for that recipe.
_Avoid_: Canonical ingredient, pantry ingredient

**Instruction**: One ordered cooking step stored as editable plain text.
_Avoid_: Direction

**Annotation**: Structured data that gives part of an instruction additional meaning. The structured object is authoritative; any visual highlight or control is a rendering of it. Removing an annotation leaves its covered text as ordinary instruction text.
_Avoid_: Markup

**Ingredient annotation**: An annotation that links instruction text to an existing recipe ingredient. Opening it shows that recipe ingredient and its quantity.
_Avoid_: Ingredient mention

**Timer annotation**: An annotation that represents a fixed duration or duration range within an instruction.
_Avoid_: Time mention

**Exact ingredient match**: A case-insensitive, whole-name match between instruction text and one unambiguous recipe ingredient. When possible matches overlap, the longest recipe ingredient name wins.
_Avoid_: Semantic match, fuzzy match

**Automatic annotation**: An annotation created by the user-triggered exact matcher without a review step. The action annotates valid matches immediately and can be undone.
_Avoid_: Suggested annotation

**Manual annotation**: An annotation the cook creates with an ingredient or timer toolbar action. Its covered text may differ from the linked recipe ingredient's name.
_Avoid_: Handwritten markup
