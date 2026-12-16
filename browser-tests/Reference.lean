/-
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Eric Vergo, GPT-6.3 Astra (OpenAI)
-/
import VersoManual
import VersoManual.Html.Style

open Verso.Genre Manual
open Verso.Genre.Manual.InlineLean

-- The 99-column example tests line wrapping in print.
set_option verso.code.warnLineLength 100 in
#docs (Manual) referenceBook "Reference" :=
:::::::
Read the {ref "instructions"}[instructions].

# Instructions
%%%
tag := "instructions"
%%%

: Tactic state

  Read the target after `⊢`.

: Expected type

  Check the type at the cursor.

```
lake build
```

```lean (name := count)
#eval "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcdefghijklmnopqrstuv".length
```

```leanOutput count
84
```
:::::::

/-- Render the test manual with the optional stylesheet. -/
def main (args : List String) : IO UInt32 :=
  let base : RenderConfig := {}
  let css := Verso.Genre.Manual.Html.Css.referenceStyle
  manualMain referenceBook.toPart (options := args)
    (config := { base with extraCss := base.extraCss.insert ⟨css⟩ })
