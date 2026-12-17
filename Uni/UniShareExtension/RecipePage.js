var RecipePagePreprocessor = function () {};
RecipePagePreprocessor.prototype = {
    run: function (extensionContext) {
        var ingredientBudget = 3200;
        var instructionBudget = 3700;

        function clean(value) {
            return String(value || "").replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim();
        }

        function bounded(items, budget) {
            var result = [];
            var used = 0;
            for (var i = 0; i < items.length; i++) {
                var line = clean(items[i]).slice(0, 500);
                if (line && used + line.length + 1 <= budget) {
                    result.push(line);
                    used += line.length + 1;
                }
            }
            return result;
        }

        function* recipesIn(value) {
            if (!value || typeof value !== "object") return;
            var kind = value["@type"];
            if (kind === "Recipe" || (Array.isArray(kind) && kind.indexOf("Recipe") !== -1)) yield value;
            var children = Array.isArray(value) ? value : (value["@graph"] || []);
            for (var i = 0; i < children.length; i++) {
                yield* recipesIn(children[i]);
            }
        }

        function steps(value) {
            if (!value) return [];
            if (typeof value === "string") return [value];
            if (Array.isArray(value)) return value.flatMap(steps);
            if (value.itemListElement) return steps(value.itemListElement);
            return value.text ? [value.text] : [];
        }

        function visible(selector) {
            return Array.prototype.map.call(document.querySelectorAll(selector), function (node) {
                return node.innerText || "";
            });
        }

        function structuredRecipe(scripts, pageTitle) {
            var partial;
            for (var i = 0; i < scripts.length; i++) {
                try {
                    for (var recipe of recipesIn(JSON.parse(scripts[i].textContent))) {
                        var ingredients = bounded(Array.isArray(recipe.recipeIngredient)
                            ? recipe.recipeIngredient : [recipe.recipeIngredient], ingredientBudget);
                        var instructions = bounded(steps(recipe.recipeInstructions), instructionBudget);
                        if (!ingredients.length && !instructions.length) continue;
                        var candidate = { recipe: recipe, ingredients: ingredients, instructions: instructions };
                        if (ingredients.length && instructions.length) return candidate;
                        if (!partial && pageTitle && clean(recipe.name).toLowerCase() === pageTitle.toLowerCase()) {
                            partial = candidate;
                        }
                    }
                } catch (_) {}
            }
            return partial;
        }

        function absoluteImage(value) {
            if (Array.isArray(value)) return absoluteImage(value[0]);
            if (value && typeof value === "object") return absoluteImage(value.url || value.contentUrl);
            if (!value || typeof value !== "string") return "";
            try {
                var url = new URL(value, location.href);
                return /^https?:$/.test(url.protocol) ? url.href : "";
            } catch (_) { return ""; }
        }

        var pageTitle = clean(document.querySelector("h1")?.innerText || document.title);
        var title = pageTitle.slice(0, 180);
        var notes = [];
        var imageURL = "";
        var structured = structuredRecipe(document.querySelectorAll('script[type="application/ld+json"]'), pageTitle);
        var ingredients = structured?.ingredients || [];
        var instructions = structured?.instructions || [];

        if (!ingredients.length || !instructions.length) {
            var visibleIngredients = bounded(visible('[itemprop="recipeIngredient"], .wprm-recipe-ingredient, .tasty-recipes-ingredients li'), ingredientBudget);
            var visibleInstructions = bounded(visible('[itemprop="recipeInstructions"], .wprm-recipe-instruction-text, .tasty-recipes-instructions li'), instructionBudget);
            if (visibleIngredients.length && visibleInstructions.length) {
                // A complete card is better evidence than mixing two sources.
                structured = undefined;
                ingredients = visibleIngredients;
                instructions = visibleInstructions;
            } else {
                if (!ingredients.length) ingredients = visibleIngredients;
                if (!instructions.length) instructions = visibleInstructions;
            }
        }

        var hasRecipe = ingredients.length > 0 && instructions.length > 0;
        // Metadata follows the extracted recipe, not an unusable structured record.
        if (structured && hasRecipe) {
            title = clean(structured.recipe.name || title).slice(0, 180);
            if (structured.recipe.description) notes = [structured.recipe.description];
            imageURL = absoluteImage(structured.recipe.image);
        }

        if (!notes.length) {
            notes = visible('.wprm-recipe-notes, .tasty-recipes-notes, .recipe-notes');
        }
        notes = bounded(notes, 450);
        var postImage = document.querySelector('.post-body img, .entry-content img, article img');
        var ogImage = document.querySelector('meta[property="og:image"]');
        imageURL = imageURL || absoluteImage(postImage && (
            postImage.getAttribute("data-original") || postImage.currentSrc || postImage.src
        )) || absoluteImage(ogImage && ogImage.content);
        var text = hasRecipe
            ? [title, "Ingredients", ingredients.join("\n"), "Instructions", instructions.join("\n")]
                .concat(notes.length ? ["Notes", notes.join("\n")] : []).join("\n")
            : "";
        if (!text) {
            var recipeRoot = document.querySelector(
                '.wprm-recipe-container, .tasty-recipes, [itemtype*="schema.org/Recipe"], .recipe-card'
            ) || document.querySelector('article, main, .post-body, .entry-content');
            var lines = recipeRoot && recipeRoot.innerText
                ? recipeRoot.innerText.split(/\r?\n/).map(clean).filter(Boolean) : [];
            var ingredientIndex = lines.findIndex(function (line) { return /^ingredients:?$/i.test(line); });
            var instructionIndex = lines.findIndex(function (line, index) {
                return index > ingredientIndex && /^(?:instructions?|directions?|method):?$/i.test(line);
            });
            if (ingredientIndex >= 0 && instructionIndex > ingredientIndex) {
                var endIndex = lines.findIndex(function (line, index) {
                    return index > instructionIndex && /^(?:nutrition facts?|comments?|reviews?):?$/i.test(line);
                });
                text = [title].concat(lines.slice(ingredientIndex, endIndex < 0 ? undefined : endIndex)).join("\n");
            }
        }
        extensionContext.completionFunction({
            url: location.href.split("#")[0],
            text: text.slice(0, 8000),
            imageURL: imageURL
        });
    }
};
var ExtensionPreprocessingJS = new RecipePagePreprocessor();
