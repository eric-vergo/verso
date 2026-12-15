/-
Copyright (c) 2025 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: David Thrane Christiansen
-/
module
import VersoManual.Basic
public import VersoManual.License
public import VersoManual.LicenseInfo.Licenses
public import VersoManual.Html.JsFile
public import Verso.Code.Highlighted.WebAssets

namespace Verso.Genre.Manual

open Verso.Code
open Verso.Code.Highlighted.WebAssets

open Licenses

public class CanHighlightCode (α : Type) where
  addDependencies : α → α

/--
Add the necessary frontend dependencies for showing Verso-highlighted Lean code
-/
public def withHighlighting [CanHighlightCode α] (blockOrInline : α) : α :=
  CanHighlightCode.addDependencies blockOrInline

public def popperJs : JsFile where
  filename := "popper.min.js"
  contents := Highlighted.WebAssets.popper
  sourceMap? := some {
    filename := "popper.min.js.map"
    contents := popper.map
  }

/--
Tippy, in the build that does not add its stylesheet to the page as a `style` element when it loads
(`tippyCoreCss` is that stylesheet as a file), so that a page needs no inline style for it.
-/
public def tippyJs : JsFile where
  filename := "tippy.umd.min.js"
  after := #["popper.min.js"]
  contents := tippy.headless
  sourceMap? := some {
    filename := "tippy.umd.min.js.map"
    contents := tippy.headless.map
  }

/-- Tippy's own stylesheet. -/
public def tippyCoreCss : CssFile where
  filename := "tippy.css"
  contents := tippy.css

public def tippyCss : CssFile where
  filename := "tippy-border.css"
  contents := tippy.border.css

/-- The stylesheet of highlighted Lean code. -/
public def highlightedCodeCss : CssFile where
  filename := "verso-highlighted-code.css"
  contents := ⟨highlightingStyle⟩

/-- The script that shows the hovers of highlighted Lean code. -/
public def highlightedCodeJs : JsFile where
  filename := "verso-highlighted-code.js"
  contents := ⟨highlightedCode.js⟩
  sourceMap? := none

/--
The assets for highlighted Lean code and its hovers. KaTeX is used because docstring hovers may
include math.
-/
public def highlightAssets : HtmlAssets where
  features := {.KaTeX}
  extraJsFiles := { popperJs, tippyJs, highlightedCodeJs }
  extraCssFiles := { tippyCoreCss, tippyCss, highlightedCodeCss }
  licenseInfo := { tippy.js, popper.js }

public instance : CanHighlightCode BlockDescr where
  addDependencies b :=
    { b with toHtmlAssets := b.toHtmlAssets.combine highlightAssets }

public instance : CanHighlightCode InlineDescr where
  addDependencies i :=
    { i with toHtmlAssets := i.toHtmlAssets.combine highlightAssets }
