/-
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Eric Vergo, GPT-6.3 Astra (OpenAI)
-/
import VersoManual

open Verso.Genre Manual

#docs (Manual) sections "Section links" :=
:::::::
Follow {ref "α"}[Alpha] or {ref "β"}[Beta].

# α
%%%
tag := "α"
%%%

Alpha text.

# β
%%%
tag := "β"
%%%

Beta text.

# Topic
%%%
tag := "___"
%%%

Literal text.

# topic
%%%
tag := "a ?&+#/%"
%%%

Reserved text.

# Solo
%%%
tag := "one γ"
%%%

Solo text.

# Mixed é
%%%
tag := "Mixed é"
%%%

Accent text.

# Mixed ê
%%%
tag := "Mixed ê"
%%%

Other text.

# Combining
%%%
tag := "Mixed é"
%%%

Combining text.

# Fixed
%%%
tag := "section-945"
file := "Topic-1"
%%%

Fixed text.
:::::::

/-- Render both layouts for the browser tests. -/
def main (args : List String) : IO UInt32 :=
  manualMain sections.toPart (options := args)
