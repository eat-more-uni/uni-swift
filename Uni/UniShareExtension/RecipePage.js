var RecipePagePreprocessor = function () {};
RecipePagePreprocessor.prototype = {
    run: function (extensionContext) {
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

        function recipeIn(value) {
            if (!value || typeof value !== "object") return null;
            var kind = value["@type"];
            if (kind === "Recipe" || (Array.isArray(kind) && kind.indexOf("Recipe") !== -1)) return value;
            var children = Array.isArray(value) ? value : (value["@graph"] || []);
            for (var i = 0; i < children.length; i++) {
                var found = recipeIn(children[i]);
                if (found) return found;
            }
            return null;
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

        function absoluteImage(value) {
            if (Array.isArray(value)) return absoluteImage(value[0]);
            if (value && typeof value === "object") return absoluteImage(value.url || value.contentUrl);
            if (!value || typeof value !== "string") return "";
            try {
                var url = new URL(value, location.href);
                return /^https?:$/.test(url.protocol) ? url.href : "";
            } catch (_) { return ""; }
        }

        var title = clean(document.querySelector("h1")?.innerText || document.title).slice(0, 180);
        var ingredients = [];
        var instructions = [];
        var notes = [];
        var imageURL = "";
        var scripts = document.querySelectorAll('script[type="application/ld+json"]');
        for (var i = 0; i < scripts.length; i++) {
            try {
                var recipe = recipeIn(JSON.parse(scripts[i].textContent));
                if (recipe && (recipe.recipeIngredient || recipe.recipeInstructions)) {
                    title = clean(recipe.name || title).slice(0, 180);
                    ingredients = Array.isArray(recipe.recipeIngredient)
                        ? recipe.recipeIngredient : (recipe.recipeIngredient ? [recipe.recipeIngredient] : []);
                    instructions = steps(recipe.recipeInstructions);
                    if (recipe.description) notes = [recipe.description];
                    imageURL = absoluteImage(recipe.image);
                    break;
                }
            } catch (_) {}
        }

        // Fill only the missing half: replacing both discards usable JSON-LD
        // on pages whose other half is available only in visible markup.
        if (!ingredients.length) {
            ingredients = visible('[itemprop="recipeIngredient"], .wprm-recipe-ingredient, .tasty-recipes-ingredients li');
        }
        if (!instructions.length) {
            instructions = visible('[itemprop="recipeInstructions"], .wprm-recipe-instruction-text, .tasty-recipes-instructions li');
        }

        if (!notes.length) {
            notes = visible('.wprm-recipe-notes, .tasty-recipes-notes, .recipe-notes');
        }
        ingredients = bounded(ingredients, 3200);
        instructions = bounded(instructions, 3700);
        notes = bounded(notes, 450);
        var postImage = document.querySelector('.post-body img, .entry-content img, article img');
        var ogImage = document.querySelector('meta[property="og:image"]');
        imageURL = imageURL || absoluteImage(postImage && (
            postImage.getAttribute("data-original") || postImage.currentSrc || postImage.src
        )) || absoluteImage(ogImage && ogImage.content);
        var text = ingredients.length && instructions.length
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
