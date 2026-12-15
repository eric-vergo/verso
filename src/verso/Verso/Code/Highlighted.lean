/-
Copyright (c) 2024 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: David Thrane Christiansen
-/
module
import Lean.Data.OpenDecl
import Lean.Data.Json
import Std.Data.HashMap
public import SubVerso.Highlighting
public import Verso.Doc
import Verso.Method
import Verso.Output.Html.Markdown
public import Verso.Output.Html
import Verso.Output.TeX
meta import Verso.Instances.Deriving

open SubVerso.Highlighting
open Verso.Output Html
open Lean (Json ToJson FromJson Quote Html)
open Std (HashMap)

namespace SubVerso.Highlighting


/--
Serialize `Highlighted` code as a string.

Nothing should be assumed about the `String` output except that it can be passed to `hlFromExport`
to recover the original input.
-/
public def hlToExport (hl: SubVerso.Highlighting.Highlighted) : String :=
  hl.exportCode.toJson.compress

/--
Recover the `Highlighted` data from its serialization.

Can only be expected to work on the output of `hlToExport`, likely to panic otherwise.
-/
public def hlFromExport! (exportLit : String) : SubVerso.Highlighting.Highlighted :=
  match Lean.Json.parse exportLit with
  | .error e => panic! s!"Failed to parse Highlighted export data as JSON: {e}"
  | .ok v =>
    match SubVerso.Highlighting.ExportCode.fromJson? v with
    | .error e => panic! s!"Failed to deserialize Highlighted export data from parsed JSON: {e}"
    | .ok v' =>
      match v'.toHighlighted with
      | .error e => panic! s!"Failed to deserialize Highlighted data from export data: {e}"
      | .ok hl => hl


/--
Removes n levels of indentation from highlighted code.
-/
public partial def Highlighted.deIndent (n : Nat) (hl : Highlighted) : Highlighted :=
  (remove hl).run' (some n)
where
  remove (hl : Highlighted) : StateM (Option Nat) Highlighted := do
    match hl with
    | .token t =>
      set (none : Option Nat)
      return .token t
    | .span i x => .span i <$> remove x
    | .seq xs => .seq <$> xs.mapM remove
    | .text s | .unparsed s =>
      let mut s' := ""
      let mut iter := s.startPos
      while h : iter ≠ s.endPos do
        let c := iter.get h
        iter := iter.next h
        match c with
        | '\n' =>
          set (some n)
        | ' ' =>
          if let some (i + 1) ← get then
            set (some i)
            continue
        | _ => set (none : Option Nat)
        s' := s'.push c
      return .text s'
    | .point p s => return .point p s
    | .tactics gs x y hl => .tactics gs x y <$> remove hl

end SubVerso.Highlighting


namespace Verso.Code

/--
Creates a SubVerso highlighting context with a fresh signature cache.

By default, the context has no identifier mapping, doesn't allow definition sites, omits unparsed
text, and doesn't suppress any namespaces.
-/
public def mkHighlightingContext
    (ids : HashMap Lean.Lsp.RefIdent Lean.Lsp.RefIdent := {})
    (definitionsPossible : Bool := false)
    (includeUnparsed : Bool := false)
    (suppressNamespaces : List Lean.Name := []) :
    BaseIO Context := do
  return { ids, definitionsPossible, includeUnparsed, suppressNamespaces, sigCache := ← IO.mkRef {} }

namespace Hover
public structure Dedup (α) extends BEq α, Hashable α where
  nextId : Nat := 0
  contentId : HashMap Nat α := {}
  idContent : HashMap α Nat := {}

variable {α}

public def Dedup.empty [BEq α] [Hashable α] : Dedup α := {}

public instance [BEq α] [Hashable α] : Inhabited (Dedup α) where
  default := .empty

public def Dedup.insert (table : Dedup α) (val : α) : Nat × Dedup α :=
  if let some id := table.idContent[val]? then (id, table)
  else
    let id := table.nextId
    let _ := table.toBEq
    let _ := table.toHashable
    (id, {table with
            nextId := id + 1,
            contentId := table.contentId.insert id val,
            idContent := table.idContent.insert val id})

public def Dedup.get? (table : Dedup α) (id : Nat) : Option α := table.contentId[id]?

public def Dedup.docJson (table : Dedup Html) : Json :=
  table.contentId.fold (init := .mkObj []) fun out id html => out.setObjVal! (toString id) (.str html.render)

public structure IdSupply where
  nextId : Nat := 0

public def IdSupply.unique (supply : IdSupply) (base := "--verso-unique") : String × IdSupply :=
  (s!"{base}-{supply.nextId}", {supply with nextId := supply.nextId + 1})

public structure State (α) where
  dedup : Dedup α
  idSupply : IdSupply
  /--
  {open State}

  The hover IDs of the token kinds seen so far, to be looked up in {name}`dedup` by the token kinds'
  hover memoization keys.
  -/
  tokenHovers : HashMap String (Option Nat)

public def State.empty [BEq α] [Hashable α] : State α where
  dedup := {}
  idSupply := {}
  tokenHovers := {}

public instance [BEq α] [Hashable α] : EmptyCollection (State α) where
  emptyCollection := .empty

public instance [BEq α] [Hashable α] : Inhabited (State α) where
  default := {}

end Hover

open Hover

public structure CodeLink where
  /-- A very short description to show in hovers, like `"doc"` or `"src"` -/
  shortDescription : String
  /-- A longer description (at most one sentence) to describe the destination -/
  description : String
  /-- The actual link destination -/
  href : String
deriving Repr, DecidableEq, Ord

public instance : ToJson CodeLink where
  toJson l := json%{"short": $l.shortDescription, "long": $l.description, "href": $l.href}

public def CodeLink.inlineHtml (link : CodeLink) (text : Html) : Html :=
  html%{<a href={link.href} title={link.description}>{text}</a>}

public def CodeLink.menuHtml (link : CodeLink) : Html :=
  html%{<a href={link.href} title={link.description}>{link.shortDescription}</a>}

public def CodeLink.manyHtml (links : Array CodeLink) (text : Html) : Html :=
  if h : links.size = 1 then
    links[0].inlineHtml text
  else if h : links.size > 1 then
    let linkData := Json.arr (links.map ToJson.toJson) |>.compress
    links[0].inlineHtml text |>.setAttribute "data-verso-links" linkData
  else text

open Lean (Name FVarId Level) in
/--
Instructions for computing link targets for various code elements.

Each kind of link may have multiple destinations. The first is the default link, while the remainder
are considered alternates.
-/
public structure LinkTargets (Ctxt : Type) where
  var : FVarId → Option Ctxt → Array CodeLink := fun _ _ => #[]
  sort : Level → Option Ctxt → Array CodeLink := fun _ _ => #[]
  const : Name → Option Ctxt → Array CodeLink := fun _ _ => #[]
  option : Name → Option Ctxt → Array CodeLink := fun _ _ => #[]
  keyword : Name → Option Ctxt → Array CodeLink := fun _ _ => #[]
  definition : Name → Option Ctxt → Array CodeLink := fun _ _ => #[]
  moduleName : Name → Option Ctxt → Array CodeLink := fun _ _ => #[]

public def LinkTargets.augment (tgts1 tgts2 : LinkTargets g) : LinkTargets g where
  var fv ctxt := tgts1.var fv ctxt ++ tgts2.var fv ctxt
  sort l ctxt := tgts1.sort l ctxt ++ tgts2.sort l ctxt
  const n ctxt := tgts1.const n ctxt ++ tgts2.const n ctxt
  option o ctxt := tgts1.option o ctxt ++ tgts2.option o ctxt
  keyword kw ctxt := tgts1.keyword kw ctxt ++ tgts2.keyword kw ctxt
  definition x ctxt := tgts1.definition x ctxt ++ tgts2.definition x ctxt
  moduleName m ctxt := tgts1.moduleName m ctxt ++ tgts2.moduleName m ctxt

public  instance : Append (LinkTargets g) where
  append := LinkTargets.augment

public inductive HighlightHtmlM.CollapseGoals where
  | subsequent
  | always
  | never

public inductive HighlightHtmlM.VisibleProofStates where
  | none
  /--
  Make the given states visible.

  States are identified by the range included in the `Highlighted.tactics` constructor.
  -/
  | states (ranges : Array (Nat × Nat))
  | all
deriving ToJson, FromJson, Repr, Quote

public def HighlightHtmlM.VisibleProofStates.isVisible : HighlightHtmlM.VisibleProofStates → Nat → Nat → Bool
  | .none, _, _ => false
  | .all, _, _ => true
  | .states xs, b, e => (b, e) ∈ xs

public structure HighlightHtmlM.Options where
  inlineProofStates : Bool := true
  visibleProofStates : VisibleProofStates := .none
  collapseGoals : CollapseGoals := .subsequent
  definitionsAsTargets : Bool := true
  identifierWordBreaks : Bool := false

public structure HighlightHtmlM.Context (g : Verso.Doc.Genre) where
  linkTargets : LinkTargets g.TraverseContext
  traverseContext : g.TraverseContext
  definitionIds : Lean.NameMap String
  options : HighlightHtmlM.Options

/--
Monad used to render highlighted Verso code to HTML.

The monad enables the following features:
1. Conveying options of type `HighlightHtmlM.Options` that govern the display of a particular piece of code.
2. Conveying document-wide configurations, in particular policies for hyperlinking identifiers.
3. De-duplicating hovers, which can greatly reduce the size of generated HTML.
-/
public abbrev HighlightHtmlM g α := ReaderT (HighlightHtmlM.Context g) (StateT (State Html) Id) α

public def addHover (content : Html) : HighlightHtmlM g Nat := modifyGet fun st =>
  let (hoverId, dedup) := st.dedup.insert content
  (hoverId, {st with dedup := dedup})

public def uniqueId (base := "--verso-unique") : HighlightHtmlM g String := modifyGet fun st =>
  let (id, idSupply) := st.idSupply.unique (base := base)
  (id, {st with idSupply := idSupply})

public def withCollapsedSubgoals (policy : HighlightHtmlM.CollapseGoals) (act : HighlightHtmlM g α) : HighlightHtmlM g α :=
  withReader (fun ctx => {ctx with options := {ctx.options with collapseGoals := policy} }) act

public def withVisibleProofStates (policy : HighlightHtmlM.VisibleProofStates) (act : HighlightHtmlM g α) : HighlightHtmlM g α :=
  withReader (fun ctx => {ctx with options := {ctx.options with visibleProofStates := policy} }) act

public def withDefinitionsAsTargets (saveIds : Bool) (act : HighlightHtmlM g α) : HighlightHtmlM g α :=
  withReader (fun ctx => {ctx with options := {ctx.options with definitionsAsTargets := saveIds} }) act

public def linkTargets : HighlightHtmlM g (LinkTargets g.TraverseContext) := do
  return (← readThe (HighlightHtmlM.Context g)).linkTargets

public def options : HighlightHtmlM g HighlightHtmlM.Options := do
  return (← readThe (HighlightHtmlM.Context g)).options

section
open Lean
open Verso.Output.Html

public def constLink (constName : Name) (content : Html) (ctxt : Option g.TraverseContext := none) : HighlightHtmlM g Html := do
  return CodeLink.manyHtml ((← linkTargets).const constName ctxt) content

public def optionLink (optionName : Name) (content : Html) (ctxt : Option g.TraverseContext := none) : HighlightHtmlM g Html := do
  return CodeLink.manyHtml ((← linkTargets).option optionName ctxt) content

public def varLink (varName : FVarId) (content : Html) (ctxt : Option g.TraverseContext := none) : HighlightHtmlM g Html := do
  return CodeLink.manyHtml ((← linkTargets).var varName ctxt) content

public def kwLink (kind : Name) (content : Html) (ctxt : Option g.TraverseContext := none) : HighlightHtmlM g Html := do
  return CodeLink.manyHtml ((← linkTargets).keyword kind ctxt) content

public def defLink (defName : Name) (content : Html) (ctxt : Option g.TraverseContext := none) : HighlightHtmlM g Html := do
  return CodeLink.manyHtml ((← linkTargets).definition defName ctxt) content

public def moduleNameLink (modName : Name) (content : Html) (ctxt : Option g.TraverseContext := none) : HighlightHtmlM g Html := do
  return CodeLink.manyHtml ((← linkTargets).moduleName modName ctxt) content
end

public defmethod Token.Kind.addLink (tok : Token.Kind) (content : Html) : HighlightHtmlM g Html := do
  let ctxt := (← read).traverseContext
  match tok with
  | .const x _ _ false _ => constLink x content (some ctxt)
  | .const x _ _ true _ => defLink x content (some ctxt)
  | .option o .. => optionLink o content (some ctxt)
  | .var x .. => varLink x content (some ctxt)
  | .keyword (some k) .. => kwLink k content (some ctxt)
  | .moduleName m =>
    moduleNameLink m content (some ctxt)
  | _ => pure content

/--
Removes trailing whitespace from highlighted code.
-/
public partial defmethod Highlighted.trimRight (hl : Highlighted) : Highlighted :=
  match hl with
  | .text str | .unparsed str => .text str.trimAsciiEnd.copy
  | .token .. => hl
  | .span infos hl => .span infos hl.trimRight
  | .tactics info startPos endPos hl => .tactics info startPos endPos hl.trimRight
  | .point .. => hl
  | .seq hls => Id.run do
    let mut hls := hls
    repeat
      if let some last := hls.back? then
        let last := last.trimRight
        if last.isEmpty then
          hls := hls.pop
        else
          hls := hls.set! (hls.size - 1) last
          break
      else break
    .seq hls

/--
Removes leading whitespace from highlighted code.
-/
public partial defmethod Highlighted.trimLeft (hl : Highlighted) : Highlighted :=
  match hl with
  | .text str | .unparsed str => .text str.trimAsciiStart.copy
  | .token .. => hl
  | .span infos hl => .span infos hl.trimLeft
  | .tactics info startPos endPos hl => .tactics info startPos endPos hl.trimLeft
  | .point .. => hl
  | .seq hls => Id.run do
    let mut hls := hls
    repeat
      if h : hls.size > 0 then
        let first := hls[0].trimLeft
        if first.isEmpty then
          hls := hls.drop 1
        else
          hls := hls.set 0 first
          break
      else break
    .seq hls

/--
Removes leading and trailing whitespace from highlighted code.
-/
public defmethod Highlighted.trim (hl : Highlighted) : Highlighted := hl.trimLeft.trimRight

/--
Removes redundant proof states. A proof state is redundant if either it has no open goals and ends
at the same position as a surrounding state, or when it has the same goals and source range as a
surrounding state. This relies on the positions tracked for the goal states being accurate.

This is to prevent extra nested widgets for tactics that themselves contain tactic scripts or that
elaboration records more than once at the same position.
-/
public partial defmethod Highlighted.elideRedundantProofStates
    (hl : Highlighted) (goalEnds : Array Nat := #[])
    (seen : Array (Array (Highlighted.Goal Highlighted) × Nat × Nat) := #[]) : Highlighted :=
  match hl with
  | .seq hls => .seq (hls.map (·.elideRedundantProofStates goalEnds seen))
  | .span infos hl => .span infos (hl.elideRedundantProofStates goalEnds seen)
  | .tactics info startPos endPos hl =>
    if (info.isEmpty && goalEnds.contains endPos) || seen.contains (info, startPos, endPos) then
      hl.elideRedundantProofStates goalEnds seen
    else
      let goalEnds := if info.isEmpty then goalEnds else goalEnds.push endPos
      .tactics info startPos endPos
        (hl.elideRedundantProofStates goalEnds (seen.push (info, startPos, endPos)))
  | .token .. | .text .. | .unparsed .. | .point .. => hl

public defmethod Highlighted.trimOneLeadingNl : Highlighted → Highlighted
  | .text s => .text <| (s.dropPrefix "\n").copy
  | .unparsed s => .unparsed <| (s.dropPrefix "\n").copy
  | .seq xs =>
    let i? := xs.findIdx? (!·.isEmpty)
    match h : i? with
    | some i =>
      have : i < xs.size := (Array.findIdx?_eq_some_iff_findIdx_eq.mp h).left
      xs.extract (i+1) |>.foldl (init := trimOneLeadingNl xs[i]) (· ++ ·)
    | none => .empty
  | hl@(.point ..) | hl@(.token ..) => hl
  | .tactics i s e hl => .tactics i s e (trimOneLeadingNl hl)
  | .span i hl => .span i (trimOneLeadingNl hl)

public defmethod Highlighted.trimOneTrailingNl : Highlighted → Highlighted
  | .text s => .text <| (s.dropSuffix "\n").copy
  | .unparsed s => .unparsed <| (s.dropSuffix "\n").copy
  | .seq xs =>
    let ni? := xs.reverse.findIdx? (!·.isEmpty)
    match h : ni? with
    | some ni =>
      let i := xs.size - ni - 1
      have := (Array.findIdx?_eq_some_iff_findIdx_eq.mp h).left
      have : i < xs.size := by grind
      .seq (xs.extract (stop := i) ++ #[trimOneTrailingNl xs[i]])
    | none => .empty
  | hl@(.point ..) | hl@(.token ..) => hl
  | .tactics i s e hl => .tactics i s e (trimOneTrailingNl hl)
  | .span i hl => .span i (trimOneTrailingNl hl)

public defmethod Highlighted.containsNewline : (t : Highlighted) → Bool
  | .text s => s.contains '\n'
  | .unparsed s => s.contains '\n'
  | .seq xs => xs.any containsNewline
  | (.point ..) | (.token ..) => False
  | .tactics _ _ _ hl => hl.containsNewline
  | .span _ hl => hl.containsNewline

/-- Renders a docstring's Markdown for display in a hover. -/
def docstringHtml (markdown : String) : Html :=
  html%{<div class="docstring">{Markdown.toHtml markdown (math := true)}</div>}

/-- Renders a token kind's hover and adds it to the hover table, returning its ID. -/
defmethod Token.Kind.addHover? (tok : Token.Kind) : HighlightHtmlM g (Option Nat) :=
  match tok with
  | .const _n sig doc _ sigFmt =>
    let docs :=
      match doc with
      | none => .empty
      | some txt => separatedDocs txt
    match sigFmt with
    | some fmt => some <$> addHover html%{<code data-rich-format={fmt}>{sig}</code>{docs}}
    | none => some <$> addHover html%{<code>{sig}</code>{docs}}
  | .anonCtor _n sig doc sigFmt =>
    let docs :=
      match doc with
      | none => .empty
      | some txt => separatedDocs txt
    match sigFmt with
    | some fmt => some <$> addHover html%{<code data-rich-format={fmt}>{sig}</code>{docs}}
    | none => some <$> addHover html%{<code>{sig}</code>{docs}}
  | .option optName _declName doc =>
    let docs := match doc with
      | none => .empty
      | some txt => separatedDocs txt
    some <$> addHover html%{<code>{toString optName}</code>{docs}}
  | .keyword _ _ none => pure none
  | .keyword _ _ (some doc) => some <$> addHover (docstringHtml doc)
  | .var _ type tyFmt =>
    match tyFmt with
    | some fmt => some <$> addHover html%{<code data-rich-format={fmt}>{type}</code>}
    | none => some <$> addHover html%{<code>{type}</code>}
  | .str (some s) _ =>
    some <$> addHover html%{<code><span class="literal string">{s.quote}</span> : String</code>}
  | .str none _ => pure none
  | .char c =>
    some <$> addHover html%{<code><span class="literal char">{s!"{repr c}"}</span> : Char</code>}
  | .withType t =>
    some <$> addHover html%{<code>{t}</code>}
  | .num (some t) _ =>
    some <$> addHover html%{<code>{t}</code>}
  | .sort (some doc) =>
    some <$> addHover (docstringHtml doc)
  | .levelConst i =>
    some <$> addHover (docstringHtml (s!"The universe level {i}"))
  | .levelVar x =>
    some <$> addHover (docstringHtml (s!"The universe parameter {x}"))
  | .levelOp op =>
    let doc? :=
      match op with
      | "max" =>
        some "The maximum of two universes."
      | "imax" =>
        some "The impredicative maximum of two universes:\n\n * `imax u 0 = 0`\n * `imax u (v+1) = max u (v+1)`"
      | _ => none
    doc?.mapM fun doc =>
     addHover (docstringHtml doc)
  | _ => pure none
where
  separatedDocs txt :=
    html%{<span class="sep"/>{docstringHtml txt}}

/--
Returns a string that determines a token kind's hover. Token kinds with the same key have the same
hover.

The key is the token kind's JSON encoding without the fields that never affect a hover:
 * the occurrence tags of keywords and other syntax atoms
 * whether a constant's occurrence is a definition site.
-/
defmethod Token.Kind.hoverMemoKey (tok : Token.Kind) : String :=
  let tok : Token.Kind :=
    match tok with
    | .keyword n _ doc => .keyword n none doc
    | .delim n _ doc => .delim n none doc
    | .operator n _ doc => .operator n none doc
    | .bracket n _ doc => .bracket n none doc
    | .separator n _ doc => .separator n none doc
    | .const n sig doc _ sigFmt => .const n sig doc false sigFmt
    | k => k
  (Lean.toJson tok).compress

/--
Returns the ID of a token kind's hover, if it has one. Token kinds with the same hover memoization
key share one rendering of their hover.
-/
defmethod Token.Kind.hover? (tok : Token.Kind) : HighlightHtmlM g (Option Nat) := do
  let memoKey := tok.hoverMemoKey
  if let some hover := (← get).tokenHovers[memoKey]? then return hover
  let hover ← tok.addHover?
  modify fun st => { st with tokenHovers := st.tokenHovers.insert memoKey hover }
  return hover

public defmethod Lean.MessageSeverity.«class» : Lean.MessageSeverity → String
  | .information => "information"
  | .warning => "warning"
  | .error => "error"

public defmethod Highlighted.Span.Kind.«class» : Highlighted.Span.Kind → String
  | .info => "information"
  | .warning => "warning"
  | .error => "error"

public defmethod Token.Kind.«class» (k : Token.Kind) : String := k.cssClass

public defmethod Token.Kind.data (k : Token.Kind) : String := k.binding

public defmethod Token.Kind.idAttr : Token.Kind → HighlightHtmlM g (Array (String × String))
  | .const n _ _ true _ => do
    if (← read).options.definitionsAsTargets then
      if let some id := (← read).definitionIds.find? n then
        return #[("id", id)]
    pure #[]
  | _ => pure #[]

/--
Returns the string component of the token as HTML.

If `HighlightHtmlM.Options.identifierWordBreaks` is true, soft-hyphen opportunities are inserted
after each dot. This allows browsers to wrap long qualified names at reasonable points.
-/
defmethod Token.htmlContent (tok : Token) : HighlightHtmlM g Html := do
  let content := tok.content
  if (← read).options.identifierWordBreaks then
    let mut html := .empty
    let mut str := ""
    let mut iter := content.startPos
    while h : iter ≠ content.endPos do
      let c := iter.get h
      iter := iter.next h
      str := str.push c
      if c == '.' then
        html := html ++ .text str
        str := ""
        if iter ≠ content.endPos then
          html := html ++ .raw "&shy;"
    if !str.isEmpty then html := html ++ .text str
    return html
  else
    return content

public defmethod Token.toHtml (tok : Token) : HighlightHtmlM g Html := do
  let idAttr ← tok.kind.idAttr
  let hoverAttr :=
    if let some i := (← tok.kind.hover?) then
      #[("data-verso-hover", toString i)]
    else #[]
  tok.kind.addLink html%{
    <span class={tok.kind.«class» ++ " token"} data-binding={tok.kind.data} {...hoverAttr} {...idAttr}>{← tok.htmlContent}</span>
  }

public defmethod Highlighted.Goal.toHtml (exprHtml : expr → HighlightHtmlM g Html) (index : Nat) : Highlighted.Goal expr → HighlightHtmlM g Html
  | {name, goalPrefix, hypotheses, conclusion, ..} => do
    let hypsHtml : Html ←
      if hypotheses.size = 0 then pure .empty
      else pure html%{
        <span class="hypotheses">
          {← hypotheses.mapM fun
              | ⟨names, t, _⟩ => do pure html%{
                  <span class="hypothesis">
                    <span class="name">{(← names.mapM (·.toHtml)).toList.intersperse html%{{" "}} }</span><span class="colon">:</span>
                    <span class="type">{← exprHtml t}</span>
                  </span>
                }
          }
        </span>
      }
    let conclHtml ← do pure html%{
        <span class="conclusion">
          <span class="prefix">{goalPrefix}</span><span class="type">{← exprHtml conclusion}</span>
        </span>
      }
    let collapsePolicy := (← options).collapseGoals
    let id ← uniqueId
    pure html%{
      <span class="goal">
        { match name with
          | none => html%{
             {hypsHtml}
             {conclHtml}
            }
          | some n => html%{
              <span class="labeled-case" {...openAttr collapsePolicy index}>
                <label class="case-label">
                  <input type="checkbox" id={id} {...openAttr collapsePolicy index}/>
                  <span for={id} class="goal-name">{n}</span>
                </label>
               {hypsHtml}
               {conclHtml}
              </span>
            }
        }
      </span>
    }
  where
    openAttr policy index :=
      match policy with
      | .always => #[]
      | .never => #[("checked", "checked")]
      | .subsequent => if index = 0 then #[("checked", "checked")] else #[]

public partial defmethod Highlighted.MessageContents.toHtml (expandTraces : List Lean.Name) (maxTraceDepth : Nat) (exprHtml : expr → HighlightHtmlM g Html) : Highlighted.MessageContents expr → HighlightHtmlM g Html
  | .text s => pure html%{<span class="text">{s}</span>}
  | .term e => do return html%{<span class="highlighted">{← exprHtml e}</span>}
  | .append xs => xs.foldlM (init := Html.empty) fun html m =>
      (html ++ ·) <$> m.toHtml expandTraces maxTraceDepth exprHtml
  | .trace cls msg children collapsed => do
    let msgHtml ← msg.toHtml expandTraces maxTraceDepth exprHtml
    let collapsed := collapsed && cls ∉ expandTraces
    let childHtml ←
      if maxTraceDepth = 0 then pure Html.empty
      else
        let cs ← children.mapM (·.toHtml expandTraces (maxTraceDepth - 1) exprHtml)
        pure html%{<ul class="trace-children">{cs.map (html%{<li>{·}</li>})}</ul>}
      if children.size > 0 then return html%{
        <details class="trace" role="group" {...if collapsed then #[] else #[("open", "open")]}><summary><span class="trace-class">{s!"[{cls}]"}</span> {msgHtml}</summary>{childHtml}</details>
      } else return html%{
        <span class="trace"><span class="trace-class">{s!"[{cls}]"}</span> {msgHtml}</span>
      }

  | .goal g => g.toHtml exprHtml 0


def spanClass (infos : Array (Highlighted.Span.Kind × α)) : Option String := Id.run do
  let mut k := none
  for (k', _) in infos do
    if let some k'' := k then k := maxKind k' k''
    else k := k'
  k.map (·.«class»)
where
  maxKind : Highlighted.Span.Kind → Highlighted.Span.Kind → Highlighted.Span.Kind
    | .error, _ => .error
    | .warning, .error => .error
    | .warning, _ => .warning
    | .info, other => other

/-- HTML that renders no visible content. -/
partial def isEmptyHtml : Html → Bool
  | .text s | .raw s => s.isEmpty
  | .seq xs => xs.all isEmptyHtml
  | .element .. => false

/--
Removes the attributes named in `attrs` from `html`, returning their values alongside the
remaining HTML. The search descends while unambiguous (through tags, and through sequences
that hold a single element once empty text is trimmed), and takes each attribute from the
outermost element that carries it.
-/
partial def takeAttrs (attrs : Array String) (html : Html) : Array (String × String) × Html :=
  go attrs html
where
  go (remaining : Array String) : Html → Array (String × String) × Html
    | html@(.element name as contents) =>
      let here := as.filter (remaining.contains ·.1)
      let (found, contents') := go (remaining.filter (fun r => !here.any (·.1 == r))) contents
      if here.isEmpty && found.isEmpty then (#[], html)
      else (here ++ found, .element name (as.filter (!remaining.contains ·.1)) contents')
    | html@(.seq xs) =>
      let trimmed := xs.popWhile isEmptyHtml
      let trimmed := trimmed.extract (trimmed.findIdx (!isEmptyHtml ·)) trimmed.size
      if h : trimmed.size = 1 then
        let (found, x) := go remaining trimmed[0]
        if found.isEmpty then (#[], html) else (found, x)
      else (#[], html)
    | html => (#[], html)

/--
Normalizes the sequence structure of highlighted code: empty text is removed from the ends
of each sequence, and a sequence around a single element becomes that element.
-/
public partial defmethod Highlighted.normalize : Highlighted → Highlighted
  | .seq xs =>
    let xs := (xs.map normalize).popWhile (·.isEmpty)
    let xs := xs.extract (xs.findIdx (!·.isEmpty)) xs.size
    if h : xs.size = 1 then xs[0]
    else .seq xs
  | .span infos hl => .span infos hl.normalize
  | .tactics i s e hl => .tactics i s e hl.normalize
  | hl => hl

public partial defmethod Highlighted.toHtml : Highlighted → HighlightHtmlM g Html
  | .token t => t.toHtml
  | .text str | .unparsed str => pure html%{<span class="inter-text">{str}</span>}
  | .span infos hl =>
    if let some cls := spanClass infos then do
      -- A span around a single token shares the token's extent, so the token's documentation
      -- and extra link targets become part of the span's hover, which shows all of the
      -- content for that extent in one place.
      let hl := hl.normalize
      let inner ← toHtml hl
      let (spanAttrs, inner) :=
        if let .token _ := hl then
          takeAttrs #["data-verso-hover", "data-verso-links"] inner
        else (#[], inner)
      pure html%{<span class={"has-info " ++ cls} {...spanAttrs}>
          <span class="hover-container">
            <span class={"hover-info messages"}>
              {← infos.mapM fun (s, info) => do return html%{
                <code class={"verso-message " ++ s.«class»}>{← info.toHtml [] 10 toHtml}</code>}
              }
            </span>
          </span>
          {inner}
        </span>
      }
    else
      panic! "No highlights!"
      --toHtml hl
  | .tactics info startPos endPos hl => do
    if (← options).inlineProofStates then
      let visibleStates := (← options).visibleProofStates
      let checkedAttr :=
        if visibleStates.isVisible startPos endPos then #[("checked", "checked")] else #[]
      let id ← uniqueId (base := s!"tactic-state-{hash info}-{startPos}-{endPos}")
      pure html%{
        <span class="tactic">
          <label for={id}>{← toHtml hl}</label>
          <input type="checkbox" class="tactic-toggle" id={id} {...checkedAttr}/>
          <span class="tactic-state">
            {← if info.isEmpty then
                pure html%{All goals completed! 🐙}
              else
                info.mapIdxM (fun i x => x.toHtml toHtml i)}
          </span>
        </span>
      }
    else
      toHtml hl
  | .point s info => do
    let info ← info.toHtml [] 10 toHtml
    return html%{
      <span class={"verso-message " ++ s.«class»}>{info}</span>
    }
  | .seq hls => hls.mapM toHtml

public defmethod Highlighted.blockHtml (contextName : String) (code : Highlighted) (trim : Bool := true) (htmlId : Option String := none) : HighlightHtmlM g Html := do
  let code := (if trim then code.trim else code).elideRedundantProofStates
  let idAttr := htmlId.map (fun x => #[("id", x)]) |>.getD #[]
  pure html%{<code class="hl lean block" data-lean-context={toString contextName} {...idAttr}>{ ← code.toHtml }</code>}

public defmethod Highlighted.inlineHtml (contextName : Option String) (code : Highlighted) (trim : Bool := true) (htmlId : Option String := none) : HighlightHtmlM g Html := do
  let code := (if trim then code.trim else code).elideRedundantProofStates
  let idAttr := htmlId.map (fun x => #[("id", x)]) |>.getD #[]
  if let some ctx := contextName then
    pure html%{<code class="hl lean inline" data-lean-context={toString ctx} {...idAttr}>{ ← code.toHtml }</code>}
  else
    pure html%{<code class="hl lean inline" {...idAttr}>{ ← code.toHtml }</code>}

public defmethod Highlighted.Message.toHtml (message : Highlighted.Message) (expandTraces : List Lean.Name) (maxTraceDepth : Nat := 10) : HighlightHtmlM g Html := do
  let contents ← message.contents.toHtml expandTraces maxTraceDepth (·.toHtml)
  return html%{<span class={s!"verso-message"}>{contents}</span>}

public defmethod Highlighted.Message.blockHtml (message : Highlighted.Message) (summarize : Bool) (expandTraces : List Lean.Name := []) (maxTraceDepth : Nat := 10) : HighlightHtmlM g Html := do
  let wrap html :=
    if summarize then html%{<details class={s!"lean-output {message.severity.class}"}><summary>Expand...</summary><pre class="hl lean">{html}</pre></details>}
    else html%{<pre class={s!"hl lean lean-output {message.severity.class}"}>{html}</pre>}
  wrap <$> message.toHtml expandTraces (maxTraceDepth := maxTraceDepth)


/--
CSS rules that style highlighted Lean code, including its tokens, messages, and proof states.

Pages that contain highlighted code should include these rules in a stylesheet. The colors and
fonts that the rules apply are controlled by CSS variables, documented in `verso-vars.css`.
-/
public def highlightingStyle : String := include_str "../../../../static-web/highlighted-code.css"

/--
A JavaScript expression that fetches hover content from `-verso-docs.json` in the site root.

This is the default means by which the code generated by `highlightingJs` obtains hover content.
-/
public def fetchDocsJson : String :=
"fetch(\"-verso-docs.json\").then((resp) => resp.json())"

/--
JavaScript code that implements the interactive features of highlighted Lean code, displaying
hovers and highlighting other occurrences of an identifier.

It obtains the hover content from the function `window.versoLoadDocData` when the page defines one,
and from `-verso-docs.json` in the site root otherwise, so a site can load it as a file.
-/
public def highlightedCode.js : String := include_str "../../../../static-web/highlighted-code.js"

/--
JavaScript code that implements the interactive features of highlighted Lean code, displaying
hovers and highlighting other occurrences of an identifier, for inclusion in a `<script>` element.

The parameter `highlightJsonPromise` is a JavaScript expression that evaluates to a promise
that provides the hover content.
-/
public def highlightingJs (highlightJsonPromise : String := fetchDocsJson) : String :=
  s!"window.versoLoadDocData = () => ({highlightJsonPromise});\n" ++ highlightedCode.js
