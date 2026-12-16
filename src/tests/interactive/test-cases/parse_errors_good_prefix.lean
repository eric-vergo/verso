import Verso

/-!
This test checks, through the language server, that the part of a block before a parse error keeps
its hovers, highlights and definitions. It matters when you change a block parser, its error
recovery or an elaborator. The editor offers these features while a block is being typed.

The document defines the link label `park`. Two paragraphs use it and the role `hig`. The first
paragraph is valid. The second paragraph is the same up to its end, where an unfinished role makes a
parse error. In each paragraph, the runner asks for the hover and the highlights of the label, and
for the hover and the definition of the role name.

The hovers and the definition are the same in both paragraphs. The hover of the label says that the
label is the name of a footnote or a link reference. The hover of the role name is the role's
documentation, and its definition is the role's declaration in this file. After synchronization,
both highlight requests must find the definition and both uses, including the recovered use.

A separate edit checks the highlights at a fixed cursor position before and after the user adds
a paragraph with an unfinished role.
-/

open Lean Verso Doc Elab

/-- A genre with no extensions of its own. -/
def TestGenre : Genre where
  PartMetadata := Unit
  Block := Empty
  Inline := Empty
  TraverseContext := Unit
  TraverseState := Unit

/-- Emphasizes its contents. -/
@[role]
def hig : RoleExpanderOf Unit
  | (), contents => do
    let contents ← contents.mapM elabInline
    ``(Verso.Doc.Inline.emph #[$contents,*])
--^ sync
#doc (TestGenre) "Notes" =>

[park]: https://example.com/park

We walked to [the park][park] and saw {hig}[a heron] by {hig}[the lake].
                        --^ textDocument/hover
                        --^ textDocument/documentHighlight
                                       --^ textDocument/hover
                                       --^ textDocument/definition

We walked to [the park][park] and saw {hig}[a heron] by {hig
                        --^ textDocument/hover
                        --^ textDocument/documentHighlight
                                       --^ textDocument/hover
                                       --^ textDocument/definition
-- RESET
import Verso

/-!
The cursor stays on the first use. The new paragraph adds one use before a parse error.
Wait for each version so the answer includes all the blocks in that version.
-/

#doc (.none) "Editing a link" =>

[park]: https://example.com/park

We walked to [the park][park].
                        --^ sync
                        --^ textDocument/documentHighlight
                              --⬑ insert: "\n\nWe walked to \x5bthe park\x5d\x5bpark\x5d \x7bhig"
                        --^ sync
                        --^ textDocument/documentHighlight
