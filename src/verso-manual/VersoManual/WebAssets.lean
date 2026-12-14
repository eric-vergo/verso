/-
Copyright (c) 2024 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: David Thrane Christiansen
-/
module
public meta import Init.System.FilePath
public import VersoManual.Html.CssFile
public import VersoManual.Html.JsFile

namespace Verso.Genre.Manual

public def find.js := include_str "../../../static-web/find.js"

public def tocResize.js := include_str "../../../static-web/toc-resize.js"

public def tocResizePreload.js := include_str "../../../static-web/toc-resize-preload.js"

public def themeToggle.js := include_str "../../../static-web/theme-toggle.js"

public def themePreload.js := include_str "../../../static-web/theme-preload.js"

/-!
The stylesheets and scripts of the genre's block and inline extensions. Each is a file of the site
in the Verso data directory, so pages carry no inline styles or scripts for them.
-/

/-- The stylesheet of tables. -/
public def tableCss : CssFile where
  filename := "table.css"
  contents := ⟨include_str "../../../static-web/table.css"⟩

/-- The stylesheet of diagrams. -/
public def diagramCss : CssFile where
  filename := "diagram.css"
  contents := ⟨include_str "../../../static-web/diagram.css"⟩

/-- The stylesheet of technical terms. -/
public def glossaryCss : CssFile where
  filename := "glossary.css"
  contents := ⟨include_str "../../../static-web/glossary.css"⟩

/-- The stylesheet of syntax errors in examples. -/
public def syntaxErrorCss : CssFile where
  filename := "syntax-error.css"
  contents := ⟨include_str "../../../static-web/syntax-error.css"⟩

/-- The stylesheet of the index. -/
public def theIndexCss : CssFile where
  filename := "manual-index.css"
  contents := ⟨include_str "../../../static-web/manual-index.css"⟩

/-- The stylesheet of example files. -/
public def exampleFileCss : CssFile where
  filename := "example-file.css"
  contents := ⟨include_str "../../../static-web/example-file.css"⟩

/-- The stylesheet of margin notes, which citations use too. -/
public def marginaliaCss : CssFile where
  filename := "marginalia.css"
  contents := ⟨include_str "../../../static-web/marginalia.css"⟩

/-- The script of margin notes, which citations use too. -/
public def marginaliaJs : JsFile where
  filename := "marginalia.js"
  contents := ⟨include_str "../../../static-web/marginalia.js"⟩
  sourceMap? := none
