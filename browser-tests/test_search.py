from playwright.sync_api import expect, Page


class TestSearch:
    def test_searchbar(self, server: str, page: Page):
        """Test that the search box can find suggestions."""
        page.goto(f"{server}")

        page.get_by_role("searchbox").type("syntactic ASTs libraries extensions")
        expect(page.get_by_role("searchbox")).to_match_aria_snapshot(
            '- searchbox "Search": syntactic ASTs libraries extensions'
        )
        print(page.get_by_label("Results").aria_snapshot())
        expect(page.get_by_label("Results")).to_match_aria_snapshot(
            """
          - listbox "Results":
            - option "5. Output Formats …reduce the syntactic overhead of constructing ASTs. These libraries may also be used by authors of extensions to the Manual… Writing Documentation in Lean with Verso" [selected]:
              - link "5. Output Formats …reduce the syntactic overhead of constructing ASTs. These libraries may also be used by authors of extensions to the Manual… Writing Documentation in Lean with Verso":
                - paragraph:
                  - text: 5. Output Formats …reduce the
                  - emphasis: syntactic
                  - text: overhead of constructing
                  - emphasis: ASTs.
                  - text: These
                  - emphasis: libraries
                  - text: may also be used by authors of
                  - emphasis: extensions
                  - text: to the Manual…
                - paragraph: Writing Documentation in Lean with Verso
            - listitem: Showing 1/1 results""".strip()
        )

        page.get_by_role("searchbox").clear()
        page.get_by_role("searchbox").type("Html.rewritePo")
        expect(page.get_by_label("Results")).to_match_aria_snapshot(
            """
          - listbox "Results":
            - option "Lean.Html.rewritePostM Documentation" [selected]:
              - link "Lean.Html.rewritePostM Documentation":
                - paragraph:
                  - text: Lean.
                  - emphasis: Html.rewritePo
                  - text: stM
                - paragraph: Documentation
            - listitem: Showing 1/1 results""".strip()
        )

        page.get_by_role("searchbox").type("ndsville")
        expect(page.get_by_role("searchbox")).to_match_aria_snapshot(
            '- searchbox "Search": Html.rewritePondsville'
        )
        print(page.get_by_label("Results").aria_snapshot())
        expect(page.get_by_label("Results")).to_match_aria_snapshot(
            """
          - listbox "Results":
            - listitem: No results""".strip()
        )

    def test_unicode_input(self, server: str, page: Page):
        """Test that the search box converts Unicode abbreviations."""
        page.goto(f"{server}")

        searchbox = page.get_by_role("searchbox")
        # \alpha has longer completions (alphaphi), so eager replacement won't fire.
        # Press Tab to force replacement.
        searchbox.type("\\alpha")
        searchbox.press("Tab")
        expect(searchbox).to_match_aria_snapshot('- searchbox "Search": α')

        searchbox.clear()
        # Similarly \to has longer completions (\top etc.), so use Tab.
        searchbox.type("\\to")
        searchbox.press("Tab")
        expect(searchbox).to_match_aria_snapshot('- searchbox "Search": →')

    def test_suggestion(self, server: str, page: Page):
        """Test that the search box can find suggestions."""
        page.goto(f"{server}")
        page.get_by_role("searchbox").type("Html.none")
        expect(page.get_by_role("searchbox")).to_match_aria_snapshot(
            '- searchbox "Search": Html.none'
        )
        expect(page.get_by_label("Results")).to_match_aria_snapshot(
            """
          - listbox "Results":
            - option "Lean.Html.none ↪ Lean.Html.empty Suggestion" [selected]:
              - link "Lean.Html.none ↪ Lean.Html.empty Suggestion":
                - paragraph:
                  - text: Lean.
                  - emphasis: Html.none
                  - text: ↪ Lean.Html.empty
                - paragraph: Suggestion
            - listitem: Showing 1/1 results""".strip()
        )

        page.get_by_role("searchbox").press("Backspace")
        page.get_by_role("searchbox").press("Backspace")
        page.get_by_role("searchbox").press("Backspace")
        page.get_by_role("searchbox").type("il")
        expect(page.get_by_role("searchbox")).to_match_aria_snapshot(
            '- searchbox "Search": Html.nil'
        )
        expect(page.get_by_label("Results")).to_match_aria_snapshot(
            """
          - listbox "Results":
            - option "Lean.Html.nil ↪ Lean.Html.empty Suggestion" [selected]:
              - link "Lean.Html.nil ↪ Lean.Html.empty Suggestion":
                - paragraph:
                  - text: Lean.
                  - emphasis: Html.nil
                  - text: ↪ Lean.Html.empty
                - paragraph: Suggestion
            - listitem: Showing 1/1 results""".strip()
        )

    def test_search_after_contents_resize(self, server: str, page: Page):
        """Releasing the divider must not dismiss a subsequent search."""
        page.clock.install()
        page.set_viewport_size({"width": 1024, "height": 800})
        page.goto(f"{server}/")
        search = page.get_by_role("searchbox")
        expect(search).to_be_visible()
        handle = page.get_by_role("separator", name="Resize table of contents")
        box = handle.bounding_box()
        assert box is not None
        x = box["x"] + box["width"] / 2
        y = box["y"] + 100

        # Keep the release and the new query together even on a slow test runner.
        page.clock.pause_at(page.evaluate("Date.now() / 1000 + 60"))
        page.mouse.move(x, y)
        page.mouse.down()
        page.mouse.move(x + 80, y)
        page.mouse.up()
        resized = handle.bounding_box()
        assert resized is not None and resized["x"] > box["x"]

        for leave in ("Escape", "Tab", "click"):
            search.click()
            search.fill("Lean")
            results = page.get_by_role("option").first
            expect(results).to_be_visible()
            page.clock.run_for(500)
            expect(search).to_be_focused()
            expect(search).to_have_attribute("aria-expanded", "true")
            expect(results).to_be_visible()

            if leave == "click":
                handle.click()
            else:
                search.press(leave)
            page.clock.run_for(500)
            expect(search).to_have_attribute("aria-expanded", "false")
            expect(results).to_be_hidden()
            if leave == "Escape":
                expect(search).to_be_focused()
            elif leave == "Tab":
                expect(search).not_to_be_focused()
