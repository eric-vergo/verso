/-
Copyright (c) 2025 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: David Thrane Christiansen
-/
module

import Std.Data.HashMap
meta import VersoUtil.BinFiles
import VersoUtil.BinFiles
import Std.Data.HashMap
public import Lean.Data.Json.FromToJson
public import Verso.Instances
public import MultiVerso.NameMap
public import Verso.Output.Html

open Std (HashMap)

set_option linter.missingDocs true
set_option doc.verso true

public section

namespace Verso.Search

open Lean

/--
How a documentation domain's entries in {lit}`xref.json` become searchable items.

All but {name (full := Searchables.js)}`js` name code that the search box itself provides, so the
site needs no code generated for the domain. Each such entry's link is the address and id of its
first item.
-/
public inductive Searchables where
  /--
  JavaScript code: a function from the domain's entry in {lit}`xref.json` to an array of searchable
  items. The search box loads it from a module that is generated for the site.
  -/
  | js (code : String)
  /-- Each canonical name of the domain is searched for. -/
  | names
  /-- The field {lit}`field` of the data of each name's first item is searched for. -/
  | dataField (field : String)
  /--
  Sections: the section number and title of each, ranked by the section's search priority (the
  data fields {lit}`sectionNum`, {lit}`title` and {lit}`searchPriority`).
  -/
  | sections
  /--
  Definitions in examples: each name, with as much of its context as tells apart the examples that
  define the same name (the data of each item, keyed by its address, has {lit}`display` and
  {lit}`context`).
  -/
  | examples
  /--
  Suggestions: the search term of each (the data field {lit}`searchTerm`), shown with the name it
  suggests (the data field {lit}`suggestedRedirect`).
  -/
  | suggestions
deriving Repr, DecidableEq, ToJson, FromJson

/--
JavaScript code is a way of making searchable items, so a domain mapper's
{lit}`dataToSearchables` can be given as code.
-/
public instance : Coe String Searchables := ⟨.js⟩

/--
The description of a way of making searchable items that the search box reads from
{lit}`search-config.json`, or {lean}`none` for JavaScript code.
-/
public def Searchables.toConfig? : Searchables → Option Json
  | .js _ => none
  | .names => some <| json%{"kind": "names"}
  | .dataField field => some <| json%{"kind": "dataField", "field": $field}
  | .sections => some <| json%{"kind": "sections"}
  | .examples => some <| json%{"kind": "examples"}
  | .suggestions => some <| json%{"kind": "suggestions"}

/--
Transforms data in a Verso documentation domain into a quick-jump item.
-/
public structure DomainMapper where
  /--
  The name to be shown in the search UI, such as {lean}`"Compiler Option"` or {lean}`"Terminology"`.
  -/
  displayName : String
  /--
  The HTML class name to apply to results from the domain.

  {open DomainMapper}

  Use {name}`quickJumpCss` to apply CSS rules based on this class name.
  -/
  className : String
  /--
  How to transform items from the domain's serialization in {lit}`xref.json` into searchable
  items: one of the ways that the search box provides, or JavaScript code.

  Searchable items are JavaScript objects with the following fields:
   * {lit}`searchKey` is the string used for fuzzy matching against the user's input
   * {lit}`address` is the link target to be used when clicking on the search result
   * {lit}`domainId` is the domain's name
   * {lit}`ref` is a representation of the value itself, used for equality comparison in case of
     duplicate search keys
  -/
  dataToSearchables : Searchables
  /--
  CSS to be used in the quick-jump box to customize results from the given domain.
  -/
  quickJumpCss : Option String := none
  /--
  JavaScript code to give a custom rendering for a searchable item. This should be a function that
  takes three arguments:

  {open DomainMapper}
   * {lit}`searchable` is a Searchable object (returned by the {name}`dataToSearchables` function)
     {lit}`Searchable` is the TypeScript type
     {lit}`{searchKey: string, address: string, domainId: string, ref?: any}`. {lit}`searchKey` is
     the text that the user can search for, {lit}`address` is the result's link destination,
     {lit}`domainId` is the name of the Verso domain, and {lit}`ref` is arbitrary data that will
     be passed to a custom rendering function if one exists.
   * {lit}`matchedParts` is an array of objects with TypeScript type
     {lit}`{t: 'text', v: string} | {t: 'highlight', v: string}`. Objects with {lit}`text` in the
     {lit}`t` field are the parts of the search result that provide context, while objects with
     {lit}`highlight` are the parts of the result that match the search string.
   * {lit}`document` is the DOM document object
  -/
  customRender : Option String := none
deriving Repr, DecidableEq, ToJson, FromJson

/--
Constructs a domain mapper whose searchable items are the domain's canonical names
({name (full := Searchables.names)}`names`).

This is suitable when the canonical name of the object is the string that users should search for.
-/
public def DomainMapper.withDefaultJs (_domain : Lean.Name) (displayName className : String) (css : Option String := none) : DomainMapper where
  displayName := displayName
  className := className
  quickJumpCss := css
  dataToSearchables := .names

/--
Is the mapper JavaScript code, which the search box loads from a generated module, rather than a
description in {lit}`search-config.json`?
-/
public def DomainMapper.isCode (mapper : DomainMapper) : Bool :=
  mapper.dataToSearchables matches .js _ || mapper.customRender.isSome

/--
Generates JavaScript code for the provided domain mapper of the domain {name}`domain`. A way of
making searchable items that the search box provides becomes a call of {lit}`searchablesOf`, from
the search box's module {lit}`domain-searchables.js`.
-/
public def DomainMapper.toJs (mapper : DomainMapper) (domain : String) : Std.Format :=
  let code := match mapper.dataToSearchables with
    | .js code => code
    | other =>
      s!"searchablesOf({(Json.str domain).compress}, {(other.toConfig?.getD .null).compress})"
  .nest 2 <| .group <|
    .text "{" ++ .line ++
    .nest 2 (.group ("dataToSearchables:" ++ .line ++ code)) ++ "," ++ .line ++
    .nest 2 (.group ("className:" ++ .line ++ .text mapper.className.quote)) ++ "," ++ .line ++
    .nest 2 (.group ("displayName:" ++ .line ++ .text mapper.displayName.quote)) ++ "," ++ .line ++
    (match mapper.customRender with
      | .none => .nil
      | .some customRender =>
          .nest 2 (.group ("customRender:" ++ .line ++ .text customRender)) ++ "," ++ .line) ++
    .text "}"

-- Objects could be included as literals, rather than defined, but that makes it more difficult to
-- debug the resulting JS code if needed.
section
private def isValidFirstChar (c : Char) : Bool :=
  c.isAlpha || c == '_' || c == '$'

private def isValidIdChar (c : Char) : Bool :=
  c.isAlphanum || c == '_' || c == '$'

private def jsReservedWords : List String := [
  "abstract", "arguments", "await", "boolean", "break", "byte", "case", "catch",
  "char", "class", "const", "continue", "debugger", "default", "delete", "do",
  "double", "else", "enum", "eval", "export", "extends", "false", "final",
  "finally", "float", "for", "function", "goto", "if", "implements", "import",
  "in", "instanceof", "int", "interface", "let", "long", "native", "new",
  "null", "package", "private", "protected", "public", "return", "short",
  "static", "super", "switch", "synchronized", "this", "throw", "throws",
  "transient", "true", "try", "typeof", "var", "void", "volatile", "while",
  "with", "yield"
]


private def isReservedWord (s : String) : Bool :=
  jsReservedWords.contains s


private def charToHex (c : Char) : String :=
  let code := c.toNat
  let hex := Nat.toDigits 16 code
  let hexString := String.ofList hex
  -- Pad to at least 2 characters
  if hexString.length = 1 then "0" ++ hexString else hexString

/--
Mangles a domain's name to that for its mapper, to be used in JS code.
-/
private def jsName (domainName : String) : String := Id.run do
  if domainName.isEmpty then return "_"

  let first := domainName.startPos.get!
  let mut out : String :=
    if isValidFirstChar first then
      first.toString
    else if first.isDigit then
      "_".push first
    else
      "_x" ++ charToHex first

  let mut iter := String.Legacy.iter domainName |>.next
  while h : iter.hasNext do
    let c := iter.curr' h
    iter := iter.next' h
    if isValidIdChar c then
      out := out.push c
    else if c == '.' then
      out := out ++ "_DOT_"
    else
      out := out ++ "_x" ++ charToHex c

  return if isReservedWord out then
    out.push '_'
  else
    out
end

/--
Site-level search priorities. Values are on a scale from {lit}`0` to {lit}`99`, with {lit}`50` as
the neutral default.

{open SearchPriorities}

The two global knobs, {name}`semantic` and {name}`fullText`, bias the balance between the
quick-jump and full-text result streams. Raising {name}`semantic` above {lean (type := "Fin 100")}`50` prioritizes
fuzzy (quick-jump) matches over full-text matches; raising {name}`fullText` does the reverse.

{name}`domains` assigns per-domain priority to the quick-jump lane, keyed by domain name (e.g.
{lean}`` `Verso.Genre.Manual.section ``). A site may boost or de-emphasize domains shipped by a
library without having to redefine the library's mapper.

All fields compose additively (in log space) with the per-item and per-section priorities in each
stream: a semantic match is scored against {name}`semantic` plus its domain entry plus its item
and section contributions; a full-text match is scored against {name}`fullText` plus its
per-document priority baked in at index time.
-/
public structure SearchPriorities where
  /-- Priority applied to all semantic (fuzzy / quick-jump) match scores. -/
  semantic : Fin 100 := 50
  /-- Priority applied to all full-text search match scores. -/
  fullText : Fin 100 := 50
  /--
  Per-domain priority for quick-jump results, keyed by domain name. Domains not listed here are
  treated as neutral.
  -/
  domains : Verso.NameMap (Fin 100) := {}
deriving Repr, BEq, ToJson, FromJson

/--
A mapping from Verso domain names to their search customizations.
-/
public abbrev DomainMappers : Type := HashMap String DomainMapper

/-- The domains of {name}`mappers` with their mappers, sorted by name. -/
private def DomainMappers.sorted (mappers : DomainMappers) : Array (String × DomainMapper) :=
  mappers.toArray.qsort (·.1 < ·.1)

open Std.Format in
/--
Generates a JavaScript module that exports, as {lit}`domainMappers`, the mappers of
{name}`mappers` that are code ({name}`DomainMapper.isCode`). The search box loads it as
{lit}`custom-domain-mappers.js` when the search configuration says that there is one
({lit}`DomainMappers.searchConfig`).
-/
public def DomainMappers.toJs (mappers : DomainMappers) : Std.Format :=
  let code := mappers.sorted.filter (·.2.isCode)
  let ms := code.foldl (init := nil) fun out (dom, m) => out ++ line ++ line ++ gen dom m
  let ms' := code.toList.map fun (dom, _) =>
    nest 2 <| group <| text dom.quote ++ ":" ++ line ++ jsName dom
  "import { searchablesOf } from \"./domain-searchables.js\";" ++ ms ++ line ++ line ++
  group (nest 2 ("export const domainMappers = {" ++ (text "," ++ line).joinSep ms') ++ line ++ "};")
where
  gen (dom : String) (m : DomainMapper) :=
    text typeComment ++ line ++
    nest 2 (group (text "const " ++ text (jsName dom) ++ " = " ++ m.toJs dom ++ ";"))

  typeComment := "/**\n * @type {DomainMapper}\n */"

/--
The configuration of the search box, which it reads from {lit}`search-config.json`: the path of the
full-page search view ({lit}`searchPagePath`, or {lit}`null`), the priorities of results
({lit}`priorities`), each domain whose mapper is not code with its display name, its class and the
way of making its searchable items ({lit}`domains`), and whether the other mappers are in a
generated module ({lit}`customDomains`, see {name}`DomainMappers.toJs`).
-/
public def DomainMappers.searchConfig (mappers : DomainMappers) (priorities : SearchPriorities := {})
    (searchPagePath : Option String := none) : Json :=
  let domains := mappers.sorted.filterMap fun (dom, m) => do
    guard !m.isCode
    let searchables ← m.dataToSearchables.toConfig?
    pure (dom, json%{"displayName": $m.displayName, "className": $m.className,
      "searchables": $searchables})
  let domainPriorities := priorities.domains.foldl (init := Json.mkObj []) fun obj k p =>
    obj.setObjVal! k.toString (toJson p.val)
  json%{
    "searchPagePath": $searchPagePath,
    "priorities": {
      "semantic": $priorities.semantic.val,
      "fullText": $priorities.fullText.val,
      "domains": $domainPriorities
    },
    "domains": $(Json.mkObj domains.toList),
    "customDomains": $(mappers.toArray.any (·.2.isCode))
  }

/--
Writes the search box's configuration for {name}`mappers` into {name}`dir`:
{lit}`search-config.json` ({name}`DomainMappers.searchConfig`) and, when some mapper is code,
{lit}`custom-domain-mappers.js` ({name}`DomainMappers.toJs`).
-/
public def DomainMappers.writeSearchConfig (mappers : DomainMappers) (dir : System.FilePath)
    (priorities : SearchPriorities := {}) (searchPagePath : Option String := none) : IO Unit := do
  IO.FS.writeFile (dir / "search-config.json")
    ((mappers.searchConfig priorities searchPagePath).pretty ++ "\n")
  if mappers.toArray.any (·.2.isCode) then
    IO.FS.writeFile (dir / "custom-domain-mappers.js") ((mappers.toJs).pretty (width := 70) ++ "\n")

/--
Collects the CSS customizations for each domain.

Domain mappers scope their rules under the class {lit}`.verso-search-results`, which is
applied to both the quick-jump combobox wrapper and the full-page search results list.
Using the shared class (rather than either container's id) means one rule matches
everywhere results appear.
-/
public def DomainMappers.quickJumpCss (mappers : DomainMappers) : String :=
  mappers.fold (init := "") fun css _ m =>
    match m.quickJumpCss with
    | none => css
    | some x => css ++ x ++ "\n"


section
open Verso.BinFiles

/--
The search box code
-/
public def searchBoxCode : Array (String × ByteArray) :=
  (include_bin_dir "../../../static-web/search").map fun (name, contents) =>
    (name.dropPrefix "../../../static-web/search/" |>.copy, contents)

end

/--
The `<script>` and `<link>` tags every page needs to load the search infrastructure
(full-text index, quick-jump combobox on normal pages, plain input + live-updating
list on the full-page search view). All three HTML genres emit the same assets into
the same sibling directory (by convention {lit}`-verso-search/`), so they all include
the same fragment — returning it from one place means new search assets get picked up
by every genre at once.

{name}`searchDir` is the site-root-relative path of the directory containing the
emitted search assets. It is spliced into every {lit}`src`/{lit}`href`, with a trailing
slash added automatically if missing.
-/
public def searchAssetTags (searchDir : String := "-verso-search") : Html :=
  open Verso.Output.Html in
  let d := if searchDir.endsWith "/" then searchDir else searchDir ++ "/"
  -- Deferring the four scripts keeps them off the render-blocking path. `search-init.js` below is a
  -- `type="module"` script and is deferred implicitly; listing it last keeps it after the globals
  -- it consumes.
  html%{
    <script defer="defer" src={s!"{d}elasticlunr.min.js"}></script>
    <script defer="defer" src={s!"{d}fuzzysort.min.js"}></script>
    <script defer="defer" src={s!"{d}search-index.js"}></script>
    <script type="module" src={s!"{d}search-init.js"}></script>
    <link rel="stylesheet" href={s!"{d}search-box.css"}/>
    <link rel="stylesheet" href={s!"{d}search-page.css"}/>
    <link rel="stylesheet" href={s!"{d}search-highlight.css"}/>
    <link rel="stylesheet" href={s!"{d}domain-display.css"}/>
    <script src={s!"{d}search-highlight.js"} defer="defer"></script>
  }
