from app.page_metadata import extract_page_metadata


def test_prefers_recipe_post_image_over_sidebar_and_site_image() -> None:
    html = """
    <head><meta property="og:image" content="/site-logo.jpg"></head>
    <aside><img src="/avatar.jpg" width="50" height="50"></aside>
    <div class="post-body entry-content">
      <a href="/photos/chicken-large.jpg"><img src="/photos/chicken.jpg" width="640"></a>
    </div>
    """

    metadata = extract_page_metadata(html, "https://example.com/chicken")

    assert metadata.image_url == "https://example.com/photos/chicken-large.jpg"


def test_uses_open_graph_when_no_recipe_image_is_present() -> None:
    metadata = extract_page_metadata(
        '<meta property="og:image" content="https://cdn.example.com/soup.jpg">'
        '<meta property="og:site_name" content="Example Kitchen">',
        "https://example.com/soup",
    )

    assert metadata.image_url == "https://cdn.example.com/soup.jpg"
    assert metadata.source_name == "Example Kitchen"


def test_rejects_unsafe_image_urls() -> None:
    metadata = extract_page_metadata(
        '<div class="post-body"><img src="javascript:alert(1)"></div>'
        '<meta property="og:image" content="http://127.0.0.1/private.png">',
        "https://example.com/recipe",
    )

    assert metadata.image_url is None


def test_reads_article_labels_as_tags() -> None:
    metadata = extract_page_metadata(
        '<span class="post-labels"><a rel="tag">CHICKEN</a>'
        '<a rel="tag">ITALIAN</a><a rel="tag">chicken</a></span>',
        "https://example.com/chicken",
    )

    assert metadata.tags == ("CHICKEN", "ITALIAN")
