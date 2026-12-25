<img src="docs/logo.png" alt="Folio logo" width="128">

# Folio

A fast native macOS PDF reader, laid out like a proper reading app: tabs on top, navigation on the left, tools on the right.
It remembers every PDF you've read and the page you left it at. No account, no cloud, no paywall.

![A book open in Folio, with notes on the left and tools on the right](docs/reader.png)

| | |
|---|---|
| ![Home: carry on with your last book, or pick a recent one](docs/home.png) | ![Dark mode](docs/dark.png) |

![Two pages side by side](docs/two-pages.png)

<sub>Screenshots use sample text.</sub>

- **Tabs**: every PDF opens in a tab, next to Home. Drag to reorder, or drag one out for its own window.
- **Home**: continue your last book, or pick from everything you've opened, with how far you've read. Files are still found after you move or rename them.
- **Navigation**: page thumbnails, table of contents, all your notes, and search with every match listed.
- **Comment**: highlight in five colours, underline, strikethrough and notes. Pick a tool and mark as you go, or select text and use the bar that appears.
- **Page view**: scroll, single page, two pages, two pages with scroll, and a read mode that hides the panels. Each PDF remembers its own.
- Light and dark mode, password-protected PDFs, printing and sharing.

Highlights and notes are saved into the PDF itself as standard annotations, so other PDF apps can show them.
Nothing is written until you save (⌘S), and Folio asks before closing unsaved changes.

## Install

Requires macOS 14 or later (Apple Silicon or Intel).

**Download:** get `Folio-x.y.z.zip` from the [latest release](https://github.com/itsadityap/Folio/releases/latest),
unzip it and move Folio to **Applications**. Folio isn't notarized by Apple, so macOS blocks the first launch: open
**System Settings → Privacy & Security** and click **Open Anyway**.

**Or with the [GitHub CLI](https://cli.github.com)**, logged in, which skips that step. Quit Folio first if it's running.

```sh
gh release download --repo itsadityap/Folio --pattern 'Folio-*.zip' --clobber -O /tmp/Folio.zip \
  && rm -rf /Applications/Folio.app \
  && ditto -x -k /tmp/Folio.zip /Applications \
  && open /Applications/Folio.app
```

**Or build it yourself** with the Xcode Command Line Tools (`xcode-select --install`):

```sh
git clone https://github.com/itsadityap/Folio.git && cd Folio
./build.sh && ditto build/Folio.app /Applications/Folio.app && open /Applications/Folio.app
```

To open PDFs with Folio when you double-click them, choose **Folio → Make Folio the Default PDF App**.

## Keys

| | |
|---|---|
| ⌘1 ⌘2 ⌘3 ⌘4 | Scroll, single page, two pages with scroll, two pages |
| ← → | Previous and next page |
| ⌘+ ⌘− ⌘0 ⌘9 | Zoom in, zoom out, actual size, fit |
| ⌃⌘H ⌃⌘U ⌃⌘X | Highlight, underline, strikethrough. With nothing selected, turns the tool on; Esc turns it off |
| ⇧⌘N | Add a note |
| ⌘F, then Return or ⌘G | Search, next match |
| ⌃Tab ⌃⇧Tab ⌘W | Next tab, previous tab, close tab |
| ⌥⌘G | Go to page |
| ⌃⌘S ⌃⌘T ⌃⌘R | Navigation, tools, read mode |
| ⇧⌘H | Home |

Click a highlight or note to edit it, change its colour or delete it.

## Privacy

Your history and the cover pictures stay in `~/Library/Application Support/Folio`. Covers aren't made for password-protected PDFs.
Remove one book by right-clicking it, or everything with **File → Open Recent → Clear History…**.
The only network use is checking GitHub for updates.

## Good to know

- **Memory** depends on the PDF. Four text books open in tabs take about 215 MB: tabs in the back let go of their drawn pages. Scanned books
  use more, because macOS's PDF view keeps about 2–3 MB for every scanned page you've looked at. Quitting Folio frees it.
- Saving into a digitally signed PDF can make its signature show as invalid. Folio warns you first.
- It's a viewer: it doesn't edit a PDF's text or pages.

## Build

Swift, AppKit and PDFKit, with no dependencies.

```sh
./build.sh                   # universal build/Folio.app, runs the self-test
swift scripts/icon.swift     # redraws AppIcon.icns
```

## Release

```sh
VERSION=x.y.z ./build.sh     # after committing
git tag -a vx.y.z -m "Folio x.y.z" && git push origin main vx.y.z
gh release create vx.y.z dist/Folio-x.y.z.zip dist/Folio-x.y.z.zip.sha256 --title "Folio x.y.z" --notes "..."
```

Folio checks for a new release when it starts and every 6 hours, and offers it at the right of the tabs. Keep the asset name
`Folio-<version>.zip` and don't mark it as a pre-release: the updater relies on both.
Anyone who can publish a release here can ship an update, so keep release access tight.
