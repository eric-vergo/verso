/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Eric Vergo, Claude (Anthropic)
-/
module

public import VersoManual
import Errata

/-!
Tests for the files of the Verso data directory that a site's extensions register: the order in
which pages link the style sheets and scripts, a file registered twice, and two different files
registered under one name, which the site cannot hold.
-/

open Std
open Errata
open Verso.Genre.Manual

private def css (name text : String) : CssFile := { filename := name, contents := ⟨text⟩ }

private def js (name text : String) (defer : Bool := false) : JsFile :=
  { filename := name, contents := ⟨text⟩, defer, sourceMap? := none }

/-- Style sheets are linked sorted by name, each name once, whatever the order of registration. -/
@[test]
def styleSheetOrder : Test := do
  let forward : HtmlAssets := { extraCssFiles := HashSet.ofList [css "b.css" "b", css "a.css" "a"] }
  let backward : HtmlAssets := { extraCssFiles := HashSet.ofList [css "a.css" "a", css "b.css" "b"] }
  assertBEq #["a.css", "b.css"] forward.styleSheetNames
  assertBEq #["a.css", "b.css"] backward.styleSheetNames
  -- the genre's own sheets come with the prefix `verso-`
  let genre : HtmlAssets := { extraCssFiles := HashSet.ofList [tableCss, glossaryCss] }
  assertBEq #["verso-glossary.css", "verso-table.css"] genre.styleSheetNames

/-- A script registered twice, also with other loading options, is loaded and written once. -/
@[test]
def scriptRegisteredTwice : Test := do
  let assets : HtmlAssets :=
    { extraJsFiles := HashSet.ofList [js "a.js" "x" (defer := true), js "a.js" "x"] }
  assertBEq #["a.js"] (assets.scriptFiles.map (·.filename))
  assertBEq #[] assets.fileNameClashes
  IO.FS.withTempDir fun dir => do
    assets.writeFiles dir
    assertBEq "x" (← IO.FS.readFile (dir / "a.js"))

/-- Two different files under one name are refused, also a style sheet and a data file. -/
@[test]
def namesClash : Test := do
  let sheets : HtmlAssets := { extraCssFiles := HashSet.ofList [tableCss, css tableCss.filename "x"] }
  assertBEq #["verso-table.css"] sheets.fileNameClashes
  let mixed : HtmlAssets :=
    { extraCssFiles := HashSet.ofList [css "same" "a"]
      extraDataFiles := HashSet.ofList [{ filename := "same", contents := "b".toUTF8 }] }
  assertBEq #["same"] mixed.fileNameClashes
  IO.FS.withTempDir fun dir => do
    let attempt : IO (Option String) := do
      try sheets.writeFiles dir; pure none catch e => pure (some (toString e))
    let refused ← attempt
    match refused with
    | none => assertTrue false "two different files under one name were written"
    | some message =>
      assertContains "Two different files are registered under the same name" message
      assertContains "verso-table.css" message
    let written ← (dir / "verso-table.css").pathExists
    assertTrue (!written) "nothing is written when names clash"
