/-
Copyright (c) 2024 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: David Thrane Christiansen
-/
module
meta import Init.System.FilePath

namespace Verso.Code.Highlighted.WebAssets


public section

def popper := include_str "../../../../../vendored-js/popper/popper.min.js"

def popper.map := include_str "../../../../../vendored-js/popper/popper.min.js.map"

def tippy := include_str "../../../../../vendored-js/tippy/tippy-bundle.umd.min.js"

def tippy.map := include_str "../../../../../vendored-js/tippy/tippy-bundle.umd.min.js.map.json"

def tippy.border.css := include_str "../../../../../vendored-js/tippy/border.css"

/-- Tippy without its stylesheet, which the bundle (`tippy`) adds to the page as a `style` element
when it loads; a page that loads this build links `tippy.css` instead. -/
def tippy.headless := include_str "../../../../../vendored-js/tippy/tippy.umd.min.js"

def tippy.headless.map := include_str "../../../../../vendored-js/tippy/tippy.umd.min.js.map.json"

/-- The stylesheet that the bundle of Tippy adds to the page itself. -/
def tippy.css := include_str "../../../../../vendored-js/tippy/tippy.css"
