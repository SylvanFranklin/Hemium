#set document(title: "Hemium", author: "Hemium", description: "Keyboard guide and local build notes for macOS")
#let crimson = rgb("#850b2b")
#let ink = rgb("#221b1e")
#let gray = rgb("#675f63")
#let border = rgb("#e4dbde")
#let paper = rgb("#faf6f7")
#let typeface = ("Helvetica Neue", "Lucida Grande", "Apple Symbols")
#let mono = ("Menlo", "DejaVu Sans Mono")
#set text(font: typeface, fill: ink, size: 10.5pt)
#set par(leading: 0.62em, spacing: 0.72em)
#set page(
  paper: "us-letter",
  margin: (x: 45pt, top: 42pt, bottom: 48pt),
  footer: context [
    #set text(size: 8.5pt, fill: gray)
    #line(length: 100%, stroke: 0.55pt + border)
    #v(2pt)
    *Hemium* #h(6pt) Apple silicon #h(1fr)
    #if counter(page).get().first() == 1 [Keyboard guide] else [Local build]
    #h(10pt) #counter(page).display("01")
  ],
)
#show raw: set text(font: mono, size: 9.25pt, fill: crimson)
#show link: set text(fill: crimson, weight: "medium")
#let badge(label) = text(size: 8.4pt, tracking: 1.15pt, weight: "bold", fill: crimson, upper(label))
#let header(label, name) = {
  grid(
    columns: (64pt, 1fr),
    column-gutter: 12pt, align: horizon,
    image("assets/Hemium.png", width: 64pt, alt: "Hemium's crimson app icon"),
    [#badge(label) #v(2pt)
    #text(size: 32pt, weight: "bold", tracking: -0.95pt, name)],
  )
  v(14pt)
}
#let heading(body) = block(above: 20pt, below: 10pt)[
  #text(size: 15.5pt, weight: "bold", tracking: -0.3pt, body)
]
#let keyboard(keys) = text(font: ("Lucida Grande", "Apple Symbols"), size: 11pt, weight: "medium", keys)
#let bindings(pairs) = {
  set text(size: 10pt)
  for (action, keys) in pairs {
    block(width: 100%, above: 0pt, below: 0pt, inset: (y: 7.6pt), stroke: (bottom: 0.5pt + border))[
      #grid(columns: (1fr, auto), align: horizon, action, text(fill: crimson, keyboard(keys)))
    ]
  }
}
#let box(body) = block(width: 100%, radius: 8pt, inset: (x: 14pt, y: 12pt), fill: paper, body)

#header("macOS   /   Keyboard guide", "Hemium")
Hemium starts with tabs and an address bar. The first tab sits at the left edge. The red,
yellow and green window controls stay hidden in both windowed and full-screen browsing.

#v(9pt)
#block(width: 100%, fill: crimson, radius: 9pt, inset: (x: 16pt, y: 13pt))[
  #set text(fill: white)
  #grid(columns: (1fr, auto), align: horizon,
    text(size: 13pt, weight: "bold")[Keyboard-Only Mode],
    keyboard("⌥⌘K"),
  )
  #v(3pt)
  Use *View → Keyboard-Only Mode* to restore the usual tab, toolbar and New Tab buttons.
  Hemium remembers the choice. Security warnings and permission requests remain visible.
]

#v(10pt)
#grid(
  columns: (1fr, 1fr), column-gutter: 25pt, row-gutter: 18pt,
  [
    #heading[Tabs]
    #bindings((
      ("New tab", "⌘T"),
      ("Close tab", "⌘W"),
      ("Reopen closed tab", "⇧⌘T"),
      ("Next tab", "⌃Tab"),
      ("Previous tab", "⌃⇧Tab"),
      ("Select tab by position", "⌘1 – ⌘8"),
      ("Last tab", "⌘9"),
      ("Search open tabs", "⇧⌘A"),
    ))
  ],
  [
    #heading[Navigation]
    #bindings((
      ("Focus address bar", "⌘L"),
      ("Back", "⌘["),
      ("Forward", "⌘]"),
      ("Reload", "⌘R"),
      ("Reload without cache", "⇧⌘R"),
      ("Stop loading", "⌘."),
      ("Find on page", "⌘F"),
      ("Open settings", "⌘,"),
    ))
  ],
  [
    #heading[Windows]
    #bindings((
      ("New window", "⌘N"),
      ("New private window", "⇧⌘N"),
      ("Minimize", "⌘M"),
      ("Toggle full screen", "⌃⌘F"),
      ("Close window", "⇧⌘W"),
    ))
  ],
  [
    #heading[Menus and popups]
    #bindings((
      ("Open extensions menu", "⇧⌘E"),
      ("Move focus", "Tab / ⇧Tab"),
      ("Activate selection", "Return"),
      ("Dismiss popup", "Esc"),
      ("Open downloads", "⇧⌘J"),
    ))
  ],
)
#v(15pt)
#box[
  *Your shortcuts* #h(6pt) Hemium imports Helium’s custom shortcuts on first launch.
  To assign a shortcut to an extension, enter `chrome://extensions/shortcuts` in the address bar.
]
#v(8pt)
#align(center)[
  #set text(size: 9pt, fill: gray)
  #keyboard("⌘") Command #h(13pt) #keyboard("⌥") Option #h(13pt) #keyboard("⌃") Control #h(13pt) #keyboard("⇧") Shift
]

#pagebreak()
#header("macOS   /   Developer notes", "Build and install")
Hemium runs on Apple silicon with macOS 15 or newer. It builds on
#link("https://github.com/imputnet/helium-macos/tree/b15ddb202e766a91063d7f1ea81e554bebc7225e")[Helium 0.23.4.1]
with Chromium 159.0.8154.112. The Blood library prepares the profile, selects extensions and
handles window changes. Chromium owns the tabs, address bar, renderer and extension runtime.

#heading[Build on macOS]
Use Blood 0.0.22, Xcode with the Metal toolchain, Python 3.13, GNU coreutils, wget and zstd.
The build uses an isolated Python environment. Keep enough disk space for Chromium's sources,
toolchains and object files. A first build can take several hours.

#box[
  #grid(columns: (164pt, 1fr), row-gutter: 6pt, align: horizon,
    [`make check test`], [Check Blood and test the native window observer.],
    [`make app`], [Build and sign `.build/Hemium.app` locally.],
    [`make install`], [Install in `~/Applications/Hemium.app`.],
    [`make guide`], [Render this guide with Typst.],
  )
]
Run these commands in the repository root. Quit Hemium before replacing it. To resume an interrupted
build, run `make app` again with the same `.build` directory. Siso defaults to six jobs,
with one linker and one process per Blink generator. `JOBS=7 make app` allows one extra job when
the Blink files exist and macOS reports normal memory pressure.

#heading[First launch]
Hemium creates `~/Library/Application Support/Hemium` from selected settings in the last
Helium profile. It keeps its own Keychain entry. Your original Helium profile stays in place.
Automatic setup skips history, open tabs, cookies, passwords and vault contents.
When a site asks you to sign in again, press #keyboard("⇧⌘E") and choose your password manager.

The importer selects active store and unpacked extensions, the theme, matching native host
registrations and settings for Vimium C, Dark Reader and uBlock Origin. It skips disabled
extensions and those with restricted site grants. Local packages use developer mode.
If the store cannot be reached, a local copy can be loaded without automatic store updates.
Future changes in the two browsers are independent.

#heading[Verify a build]
With Node.js 22 or newer, run `make smoke` to check tab history and content scripts. The test
restarts Hemium to verify that extension data and first-party cookies persist.

Run `node tests/browser.mjs --from-helium` to check your active extensions. This can contact
the extension store and launch the extensions. Both tests remove their temporary profiles.

#heading[Maintenance]
The app uses a local signature. It is not notarized and has no automatic browser updates.
To update the engine, review the source pins and checksums in `tools/`, rebase the patches
against the new #link("https://github.com/imputnet/helium/tree/e90dedf85ec38c4fdf6baf7374faedf627c8c736")[Helium source]
in a fresh worktree and repeat the tests. See `LICENSE` (GPLv3) and `assets/NOTICE`.
