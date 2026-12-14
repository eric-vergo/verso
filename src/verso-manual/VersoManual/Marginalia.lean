/-
Copyright (c) 2024 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: David Thrane Christiansen
-/

module
public import Verso
public import Verso.Doc.ArgParse
public import Verso.Doc.Elab.Monad
public import Verso.Code
public import VersoManual.Basic
public import VersoManual.Html.Hoist
public meta import Verso.Doc.Elab.Inline
meta import Verso.Doc.Elab.InlineString
meta import MultiVerso.Slug
import VersoManual.WebAssets

public section

namespace Verso.Genre.Manual

open Lean Elab
open Verso ArgParse Doc Elab Genre.Manual Html Code Highlighted.WebAssets
open Verso.Genre.Manual.Html
open SubVerso.Highlighting Highlighted

open Verso.Output Html in
/--
Renders marginal content with desktop and mobile markers that refer to the note by {name}`id`, which
must be unique.

The note is hoistable up to {lean}`"margin"` barriers, and its markers are removed when marginal
content is suppressed.
-/
def Marginalia.html (content : Html) (id : String) : Html :=
  let reference := Hoist.suppressible "margin" html%{
    <span class="marginalia-reference">
      <span class="marginalia-marker marginalia-marker-desktop" aria-details={id}>
        <span class="marginalia-accessible-label">Marginal note</span>
      </span>
      <button class="marginalia-marker marginalia-marker-mobile"
              type="button"
              aria-details={id}
              popovertarget={id}>
        <span class="marginalia-accessible-label">Show marginal note</span>
      </button>
    </span>
  }
  let note := Hoist.hoist "margin" html%{
    <span class="marginalia-note" id={id} role="note" popover="auto">{content}</span>
  }
  reference ++ note

/-
This is a slight misnomer as it is not literally rendered as a margin
note, but rather a footnote. Nonetheless this code is here as it is
the TeX/PDF analogue of the marginal notes that we render in HTML for
bibliographic citations, and probably if there are other things that
we wish to render as marginal notes in HTML, arguably it makes more
stylistic sense to render them as footnotes in a fundamentally
paginated format.
-/
open Verso.Output TeX in
def Marginalia.TeX (content : TeX) : TeX :=
  \TeX{ \footnote{ \Lean{ content } } }

inline_extension Inline.margin (idSlug : String) where
  data := ToJson.toJson idSlug
  traverse id data _ := do
    let path ← (·.path) <$> read
    let hint := s!"--marginalia-{(FromJson.fromJson? data (α := String)).toOption.getD ""}"
    let _ ← Verso.Genre.Manual.externalTag id path hint
    pure none
  toTeX :=
  open Verso.Output.TeX in
  some <| fun goI _ _ content => do
    pure <| Marginalia.TeX (← content.mapM goI)
  extraCssFiles := {marginaliaCss}
  extraJsFiles := {marginaliaJs}
  toHtml :=
    open Verso.Output.Html Doc.Html.HtmlT in
    some <| fun goI id inl content  => do
      let some link := (← state).externalTags[id]?
        | panic! s!"Untagged marginalia with data {inl}"
      pure <| Marginalia.html (← content.mapM goI) link.htmlId.toString

namespace Marginalia
open Verso.Multi

/-- The number of characters from a note's text to use in its HTML `id` attribute. -/
meta def idSlugLength : Nat := 32

/--
Computes the text that seeds a margin note's HTML id from its plain-text preview: the sluggified
text, truncated to {name}`idSlugLength` characters, so that ids on a page with many notes stay
short and distinct.
-/
meta def idSlug (preview : String) : String :=
  preview.sluggify.toString.take idSlugLength |>.copy

end Marginalia

open Marginalia in
@[role]
meta def margin : RoleExpanderOf Unit
  | (), inlines => do
    let slug := idSlug <| inlineToString (← getEnv) <| mkNullNode inlines
    let content ← inlines.mapM elabInline
    ``(Doc.Inline.other (Inline.margin $(quote slug)) #[$content,*])

/--
Margin notes should be dropped from plain-text previews.
-/
@[inline_to_string Lean.Doc.Parser.Inline.role]
meta def margin.inline_to_string : InlineToString
  | _, stx => do
    let v ← Lean.Doc.RoleView.of ⟨stx⟩
    if v.name.getId ∈ [`margin, ``margin] then some "" else none
