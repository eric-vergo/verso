/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Eric Vergo, Claude (Anthropic)
-/

import Errata
import VersoManual.Html

/-!
These tests check which code a manual page carries inline, rather than in files of the site: the
`script` elements without a `src`, the `style` elements, the event-handler attributes, and raw text
that holds a `script` or `style` tag. A site served with a content security policy that allows no
inline code needs a page without any of them.
-/

namespace Verso.Tests.VersoManual.Html.PageScripts

open Lean (Html)
open Verso.Genre.Manual.Html

/-- The code that `html` carries inline, one description per occurrence. -/
def inlineCode : Html → Array String
  | .element "script" attrs children =>
    (if attrs.any (·.1 == "src") then #[] else #["script"]) ++ inlineCode children
  | .element "style" _ children => #["style"] ++ inlineCode children
  | .element tag attrs children =>
    attrs.filterMap (fun (name, _) => if name.startsWith "on" then some s!"{tag} {name}" else none)
      ++ inlineCode children
  | .seq children => children.attach.flatMap fun ⟨child, _⟩ => inlineCode child
  | .raw s =>
    if (s.splitOn "<script").length > 1 || (s.splitOn "<style").length > 1 then #["raw"] else #[]
  | .text _ => #[]

private def chapter : Toc where
  title := .text "Chapter"
  path := #["chapter"]
  id := none
  sectionNum := none
  children := []

private def toc : Toc where
  title := .text "Book"
  path := #[]
  id := none
  sectionNum := none
  children := [chapter]

private def testPage (trailingSlashRedirect : Bool) : Html :=
  page toc #["chapter"] "Chapter" (.text "Book") (.text "Text") {} {} #[]
    (trailingSlashRedirect := trailingSlashRedirect)

/-- info: #["script"] -/
#test_msgs in
#eval inlineCode (testPage true)

/-- info: #[] -/
#test_msgs in
#eval inlineCode (testPage false)

/-- info: true -/
#test_msgs in
#eval
  let html := (testPage false).render
  ["toc-resize-preload.js", "theme-preload.js", "toc-resize.js", "theme-toggle.js"].all fun f =>
    (html.splitOn s!"<script src=\"{f}\"").length == 2

end Verso.Tests.VersoManual.Html.PageScripts
