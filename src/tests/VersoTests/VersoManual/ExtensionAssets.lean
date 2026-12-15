/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Eric Vergo, Claude (Anthropic)
-/

import Errata
import VersoManual

/-!
The block and inline extensions of the Manual genre bring their stylesheets and scripts as files of
the site (`extraCssFiles`, `extraJsFiles`), not as code that every page carries inline (`extraCss`,
`extraJs`). A failure names the extensions that still bring inline code.
-/

namespace Verso.Tests.VersoManual.ExtensionAssets

open Verso.Genre.Manual

/-- info: [] -/
#test_msgs in
#eval
  let blocks := (block_extensions%).filterMap fun (name, descr) =>
    if descr.extraCss.isEmpty && descr.extraJs.isEmpty then none else some name
  let inlines := (inline_extensions%).filterMap fun (name, descr) =>
    if descr.extraCss.isEmpty && descr.extraJs.isEmpty then none else some name
  blocks ++ inlines

-- The genre's extensions are found, so the check above is not vacuous.
/-- info: true -/
#test_msgs in
#eval
  (block_extensions%).any (fun (name, _) => name == ``Block.table) &&
  (inline_extensions%).any (fun (name, _) => name == ``Inline.margin)

end Verso.Tests.VersoManual.ExtensionAssets
