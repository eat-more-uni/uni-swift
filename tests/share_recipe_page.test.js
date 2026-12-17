const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const vm = require("node:vm");

const script = fs.readFileSync(
    path.join(__dirname, "../Uni/UniShareExtension/RecipePage.js"), "utf8"
);

const ingredientSelector = '[itemprop="recipeIngredient"], .wprm-recipe-ingredient, .tasty-recipes-ingredients li';
const instructionSelector = '[itemprop="recipeInstructions"], .wprm-recipe-instruction-text, .tasty-recipes-instructions li';

function preprocess(jsonLD, nodes = {}, additionalScripts = []) {
    const document = {
        title: "Recipe page",
        querySelector: (selector) => selector === "h1"
            ? { innerText: "Toast" }
            : (nodes[selector] || [])[0]
                || selector.split(",").map((part) => (nodes[part.trim()] || [])[0]).find(Boolean) || null,
        querySelectorAll: (selector) => {
            if (selector.includes("ld+json")) {
                return (jsonLD ? [jsonLD, ...additionalScripts] : additionalScripts)
                    .map((value) => ({ textContent: JSON.stringify(value) }));
            }
            return nodes[selector] || [];
        },
    };
    const context = { document, location: { href: "https://example.com/toast" }, URL };
    vm.runInNewContext(script, context);
    let result;
    context.ExtensionPreprocessingJS.run({ completionFunction: (value) => { result = value; } });
    return result;
}

test("keeps recipe evidence from JSON-LD and bounds page text", () => {
    const result = preprocess({
        "@graph": [{
            "@type": "Recipe",
            name: "Simple Toast",
            recipeIngredient: ["1 slice bread", "1 tbsp butter"],
            recipeInstructions: [{ "@type": "HowToStep", text: "Toast the bread." }],
            image: "/photos/toast.jpg",
            recipeCategory: "Breakfast",
            keywords: "quick, breakfast",
            description: "Serve while warm.",
        }],
    });
    assert.equal(result.url, "https://example.com/toast");
    assert.match(result.text, /Simple Toast\nIngredients\n1 slice bread\n1 tbsp butter\nInstructions\nToast the bread/);
    assert.ok(result.text.length <= 8000);
    assert.equal(result.imageURL, "https://example.com/photos/toast.jpg");
    assert.equal(result.tags, undefined);
    assert.match(result.text, /Notes\nServe while warm/);
});

test("uses visible recipe fields when structured data is absent", () => {
    const result = preprocess(null, {
        [ingredientSelector]: [
            { innerText: "2 eggs" },
        ],
        [instructionSelector]: [
            { innerText: "Whisk eggs." },
        ],
        '.post-body img, .entry-content img, article img': [
            { getAttribute: () => null, currentSrc: "https://example.com/eggs.jpg" },
        ],
    });
    assert.match(result.text, /2 eggs\nInstructions\nWhisk eggs/);
    assert.equal(result.imageURL, "https://example.com/eggs.jpg");
});

test("uses the visible recipe section when a site has custom markup", () => {
    const result = preprocess(null, {
        article: [{ innerText: [
            "A long story about dinner.",
            "Ingredients",
            "2 cups red beans",
            "8 cups water",
            "Instructions",
            "Soak the beans overnight, then simmer.",
            "Nutrition Facts",
            "Calories: 100",
        ].join("\n") }],
    });
    assert.match(result.text, /Ingredients\n2 cups red beans\n8 cups water\nInstructions\nSoak the beans/);
    assert.doesNotMatch(result.text, /A long story|Nutrition Facts/);
});

test("returns only the URL when no recipe evidence is present", () => {
    const result = preprocess(null);
    assert.equal(result.text, "");
    assert.equal(result.url, "https://example.com/toast");
});

test("keeps structured ingredients when instructions are only in the visible card", () => {
    const result = preprocess({
        "@type": "Recipe", name: "TOAST", recipeIngredient: ["1 slice bread"],
        image: "/toast.jpg", description: "Serve warm.",
    }, {
        [instructionSelector]: [{ innerText: "Toast the bread." }],
    });
    assert.equal(result.text, "TOAST\nIngredients\n1 slice bread\nInstructions\nToast the bread.\nNotes\nServe warm.");
    assert.equal(result.imageURL, "https://example.com/toast.jpg");
});

test("keeps structured instructions when structured ingredients are blank", () => {
    const result = preprocess({
        "@type": "Recipe", name: "Toast", recipeIngredient: ["  "],
        recipeInstructions: [{ text: "Toast the bread." }],
    }, {
        [ingredientSelector]: [{ innerText: "1 slice bread" }],
    });
    assert.equal(result.text, "Toast\nIngredients\n1 slice bread\nInstructions\nToast the bread.");
});

const partialRecipe = {
    "@type": "Recipe", name: "Suggested Recipe", recipeIngredient: ["1 tbsp jam"], image: "/jam.jpg",
};
const completeRecipe = {
    "@type": "Recipe", name: "Actual Recipe", recipeIngredient: ["1 slice bread"],
    recipeInstructions: "Toast the bread.", image: "/toast.jpg", description: "Serve warm.",
};

for (const [location, page, additionalScripts] of [
    ["in the same graph", { "@graph": [partialRecipe, completeRecipe] }, []],
    ["in a later script", partialRecipe, [completeRecipe]],
]) {
    test(`prefers a complete structured recipe ${location} to an earlier partial one`, () => {
        const result = preprocess(page, {}, additionalScripts);
        assert.equal(result.text, "Actual Recipe\nIngredients\n1 slice bread\nInstructions\nToast the bread.\nNotes\nServe warm.");
        assert.equal(result.imageURL, "https://example.com/toast.jpg");
    });
}

test("does not combine ingredients and instructions from different structured recipes", () => {
    const result = preprocess({ "@graph": [partialRecipe, {
        "@type": "Recipe", name: "Another suggestion", recipeInstructions: "Roast the broccoli.",
    }] });
    assert.equal(result.text, "");
    assert.equal(result.imageURL, "");
});

test("keeps the page title and cover when an incomplete record falls back to article text", () => {
    const result = preprocess(partialRecipe, {
        article: [{ innerText: "Ingredients\n1 slice bread\nInstructions\nToast the bread." }],
        'meta[property="og:image"]': [{ content: "/toast.jpg" }],
    });
    assert.equal(result.text, "Toast\nIngredients\n1 slice bread\nInstructions\nToast the bread.");
    assert.equal(result.imageURL, "https://example.com/toast.jpg");
});

test("prefers a complete visible card to a partial structured record even if their titles match", () => {
    const result = preprocess({ ...partialRecipe, name: "Toast" }, {
        [ingredientSelector]: [{ innerText: "1 slice bread" }],
        [instructionSelector]: [{ innerText: "Toast the bread." }],
        'meta[property="og:image"]': [{ content: "/toast.jpg" }],
    });
    assert.equal(result.text, "Toast\nIngredients\n1 slice bread\nInstructions\nToast the bread.");
    assert.equal(result.imageURL, "https://example.com/toast.jpg");
});

test("does not combine an unrelated partial recipe with the visible instructions", () => {
    const result = preprocess(partialRecipe, {
        [instructionSelector]: [{ innerText: "Toast the bread." }],
    });
    assert.equal(result.text, "");
    assert.equal(result.imageURL, "");
});

test("does not use a matching partial record's cover without a complete recipe", () => {
    const result = preprocess({ ...partialRecipe, name: "Toast" });
    assert.equal(result.text, "");
    assert.equal(result.imageURL, "");
});
