/-
Copyright (c) 2026 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: David Thrane Christiansen
-/

/-
Tests for the wire formats of the search box's configuration: the JSON of `search-config.json`
and the JavaScript module that holds the domain mappers that are code. These are structural checks
against the emitted text, confirming that priorities appear with their configured values and that
each mapper is in the form that it needs.
-/
module

public import VersoSearch
public import VersoSearch.DomainSearch
import Errata

open Std
open Verso Search
open Errata

/-- Whether `needle` occurs in `haystack`. -/
private def omits (haystack needle : String) : Bool :=
  (haystack.splitOn needle).length == 1

/-- A mapper given as code emits its display, class, and data fields, and no priority. -/
@[test]
def mapperToJs : Test := do
  let mapper : DomainMapper :=
    { displayName := "Term", className := "term", dataToSearchables := "x => []" }
  let rendered := (DomainMapper.toJs mapper "Verso.Test").pretty (width := 70)
  assertContains "displayName:" rendered
  assertContains "\"Term\"" rendered
  assertContains "className:" rendered
  assertContains "\"term\"" rendered
  assertContains "dataToSearchables:" rendered
  assertContains "x => []" rendered
  -- The priority lives in `SearchPriorities` now, not on the mapper.
  assertTrue (omits rendered "searchPriority") "mapper output should not contain `searchPriority`"

/-- A mapper given as data, with a custom rendering, emits a call of the search box's code. -/
@[test]
def dataMapperToJs : Test := do
  let mapper : DomainMapper :=
    { displayName := "Term", className := "term", dataToSearchables := .dataField "term",
      customRender := some "(s, m, d) => d.createElement('p')" }
  let rendered := (DomainMapper.toJs mapper "Verso.Test").pretty (width := 70)
  assertContains "searchablesOf(\"Verso.Test\", {\"field\":\"term\",\"kind\":\"dataField\"})" rendered
  assertContains "customRender:" rendered

/--
The module of a mapper collection holds the mappers that are code, and only them; the configuration
describes the others and says that the module exists.
-/
@[test]
def mappersToJs : Test := do
  let code : DomainMapper :=
    { displayName := "Code", className := "code", dataToSearchables := "x => []" }
  let data : DomainMapper :=
    { displayName := "Data", className := "data", dataToSearchables := .names }
  let mappers : DomainMappers := HashMap.ofList [("Verso.Code", code), ("Verso.Data", data)]
  let rendered := (mappers.toJs).pretty (width := 70)
  assertContains "import { searchablesOf } from \"./domain-searchables.js\";" rendered
  assertContains "export const domainMappers" rendered
  assertContains "\"Verso.Code\"" rendered
  assertTrue (omits rendered "Verso.Data") "the module should not hold the mapper given as data"
  let config := (mappers.searchConfig).compress
  assertContains "\"customDomains\":true" config
  assertContains
    "\"Verso.Data\":{\"className\":\"data\",\"displayName\":\"Data\",\"searchables\":{\"kind\":\"names\"}}"
    config
  assertTrue (omits config "Verso.Code") "the configuration should not describe the code mapper"

/--
The configuration of a mapper collection holds the search priorities with the configured values,
the mappers given as data, and the path of the search page.
-/
@[test]
def searchConfig : Test := do
  let mapper : DomainMapper :=
    { displayName := "Term", className := "term", dataToSearchables := .dataField "term" }
  let mappers : DomainMappers := HashMap.ofList [("Verso.Test", mapper)]
  let priorities : SearchPriorities :=
    { semantic := 60, fullText := 40, domains := ({} : Verso.NameMap _).insert `Verso.Test 73 }
  let rendered := (mappers.searchConfig priorities (searchPagePath := some "search/")).compress
  assertContains "\"semantic\":60" rendered
  assertContains "\"fullText\":40" rendered
  assertContains "\"domains\":{\"Verso.Test\":73}" rendered
  assertContains "\"searchPagePath\":\"search/\"" rendered
  assertContains "\"customDomains\":false" rendered
  assertContains "\"searchables\":{\"field\":\"term\",\"kind\":\"dataField\"}" rendered

/-- An empty mapper collection has the neutral default priorities of `50` and no search page. -/
@[test]
def searchConfigDefaults : Test := do
  let mappers : DomainMappers := {}
  let rendered := (mappers.searchConfig).compress
  assertContains "\"semantic\":50" rendered
  assertContains "\"fullText\":50" rendered
  assertContains "\"searchPagePath\":null" rendered
  assertContains "\"customDomains\":false" rendered

/-- The priority map keys only the documents whose priority differs from neutral. -/
@[test]
def priorityMap : Test := do
  let docs : Array IndexDoc := #[
    { id := "boosted", header := "", context := #[], content := "", priority := some 80 },
    { id := "no-priority", header := "", context := #[], content := "", priority := none },
    { id := "explicit-neutral", header := "", context := #[], content := "", priority := some 50 },
    { id := "suppressed", header := "", context := #[], content := "", priority := some 10 },
    { id := "deep-subsection", header := "", context := #[], content := "", priority := some (-20) }]
  let rendered := (priorityMapJson docs).compress
  assertContains "\"boosted\":80" rendered
  assertContains "\"suppressed\":10" rendered
  assertContains "\"deep-subsection\":-20" rendered
  -- Neutral docs (`none` or `some 50`) are omitted entirely.
  for omitted in ["no-priority", "explicit-neutral"] do
    assertTrue (omits rendered omitted) s!"priorityMapJson should omit the neutral doc {omitted}"
