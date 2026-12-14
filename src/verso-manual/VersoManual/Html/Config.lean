/-
Copyright (c) 2023-2025 Lean FRO LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Author: David Thrane Christiansen
-/

module
public import Lean.Data.Html
import Verso.BEq
public import Lean.Data.Json.FromToJson
import VersoUtil.BinFiles.Z85
public import VersoManual.Html.Features
public import VersoManual.Html.JsFile
public import VersoManual.LicenseInfo

namespace Verso.Genre.Manual
open Lean

public structure HtmlConfig extends HtmlAssets where
  htmlDepth := 2
  extraFilesHtml : List (System.FilePath × String) := []
  /-- Extra elements to add to every page's `head` tag -/
  extraHead : Array Html := #[]
  /-- Extra elements to add to every page's contents -/
  extraContents : Array Html := #[]
  /-- The URL from which to draw the logo to show, if any -/
  logo : Option String := none
  /-- The URL that the logo should link to, if any (default is site root) -/
  logoLink : Option String := none
  /-- URL for source link -/
  sourceLink : Option String := none
  /-- URL for issue reports -/
  issueLink : Option String := none
  /--
  How deep should the local table of contents on each non-leaf HTML page?
  `none` means "unlimited".
  -/
  sectionTocDepth : Option Nat := some 1
  /--
  How deep should the local table of contents on the root HTML page?
  `none` means "unlimited".
  -/
  rootTocDepth : Option Nat := some 1
  /--
  Should each page start with an inline script that reloads it at its address with a trailing slash
  when the address lacks one? Relative links only work from the address with the slash, and some
  servers answer a folder's address without redirecting to it. The script is the only inline script
  that the genre itself writes into a page, so a site whose server adds the slash can turn it off
  and run under a content security policy that allows no inline scripts.
  -/
  trailingSlashRedirect : Bool := true
  -- This overrides the default value in HtmlAssets. That type may be used in other contexts where
  -- KaTeX isn't appropriate; here, we want to initialize it properly.
  features := .all

public instance : ToJson HtmlConfig where
  toJson := private fun
    | { toHtmlAssets, htmlDepth, extraFilesHtml, extraHead, extraContents, logo, logoLink, sourceLink, issueLink, sectionTocDepth, rootTocDepth, trailingSlashRedirect } =>
      json%{
        "toHtmlAssets": $toHtmlAssets,
        "htmlDepth": $htmlDepth,
        "extraFilesHtml": $extraFilesHtml,
        "extraHead": $extraHead,
        "extraContents": $extraContents,
        "logo": $logo,
        "logoLink": $logoLink,
        "sourceLink": $sourceLink,
        "issueLink": $issueLink,
        "sectionTocDepth": $sectionTocDepth,
        "rootTocDepth": $rootTocDepth,
        "trailingSlashRedirect": $trailingSlashRedirect
      }

public instance : FromJson HtmlConfig where
  fromJson? v := private do
    let toHtmlAssets <- v.getObjValAs? _ "toHtmlAssets"
    let htmlDepth <- v.getObjValAs? _ "htmlDepth"
    let extraFilesHtml <- v.getObjValAs? _ "extraFilesHtml"
    let extraHead <- v.getObjValAs? _ "extraHead"
    let extraContents <- v.getObjValAs? _ "extraContents"
    let logo <- v.getObjValAs? _ "logo"
    let logoLink <- v.getObjValAs? _ "logoLink"
    let sourceLink <- v.getObjValAs? _ "sourceLink"
    let issueLink <- v.getObjValAs? _ "issueLink"
    let sectionTocDepth <- v.getObjValAs? _ "sectionTocDepth"
    let rootTocDepth <- v.getObjValAs? _ "rootTocDepth"
    let trailingSlashRedirect <- v.getObjValAs? _ "trailingSlashRedirect"
    return { toHtmlAssets, htmlDepth, extraFilesHtml, extraHead, extraContents, logo, logoLink, sourceLink, issueLink, sectionTocDepth, rootTocDepth, trailingSlashRedirect }
