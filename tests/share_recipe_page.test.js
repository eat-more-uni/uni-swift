const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const vm = require("node:vm");

const script = fs.readFileSync(
    path.join(__dirname, "../Uni/UniShareExtension/RecipePage.js"), "utf8"
);

function preprocess(jsonLD, nodes = {}) {
    const document = {
        title: "Recipe page",
        querySelector: (selector) => selector === "h1"
            ? { innerText: "Toast" }
            : (nodes[selector] || [])[0]
                || selector.split(",").map((part) => (nodes[part.trim()] || [])[0]).find(Boolean) || null,
        querySelectorAll: (selector) => {
            if (selector.includes("ld+json")) {
                return jsonLD ? [{ textContent: JSON.stringify(jsonLD) }] : [];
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
        '[itemprop="recipeIngredient"], .wprm-recipe-ingredient, .tasty-recipes-ingredients li': [
            { innerText: "2 eggs" },
        ],
        '[itemprop="recipeInstructions"], .wprm-recipe-instruction-text, .tasty-recipes-instructions li': [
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

test("keeps structured ingredients when only instructions need a visible fallback", () => {
    const result = preprocess({
        "@type": "Recipe",
        name: "Partial Toast",
        recipeIngredient: ["1 slice bread"],
        recipeInstructions: [],
    }, {
        '[itemprop="recipeInstructions"], .wprm-recipe-instruction-text, .tasty-recipes-instructions li': [
            { innerText: "Toast the bread." },
        ],
    });
    assert.match(result.text, /Ingredients\n1 slice bread\nInstructions\nToast the bread\./);
});

test("keeps structured instructions when only ingredients need a visible fallback", () => {
    const result = preprocess({
        "@type": "Recipe",
        recipeIngredient: [],
        recipeInstructions: [{ text: "Toast the bread." }],
    }, {
        '[itemprop="recipeIngredient"], .wprm-recipe-ingredient, .tasty-recipes-ingredients li': [
            { innerText: "1 slice bread" },
        ],
    });
    assert.match(result.text, /Ingredients\n1 slice bread\nInstructions\nToast the bread\./);
});

test("returns only the URL when no recipe evidence is present", () => {
    const result = preprocess(null);
    assert.equal(result.text, "");
    assert.equal(result.url, "https://example.com/toast");
});
