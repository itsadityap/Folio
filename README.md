<img src="docs/logo.png" alt="Folio logo" width="128">

# Folio

A small native macOS PDF reader for books. It opens fast, remembers every PDF you've read and the page you left it at,
and does highlights and notes. No account, no cloud, no paywall.

![Recent: every PDF you've opened, with your progress](docs/home.png)

| | |
|---|---|
| ![Highlights and notes, listed in the sidebar](docs/notes.png) | ![Two pages side by side](docs/two-pages.png) |

![Table of contents](docs/contents.png)

<sub>Screenshots use sample text.</sub>

- **Recent**: covers of what you've opened, newest first, with how far you've read. Files are still found after you move or rename them.
- **Four views**: scroll, single page, two pages, and two pages with scroll. Each PDF remembers its own view and zoom.
- **Highlights** in five colours, and underline. Select text and press the highlighter, or turn it on and mark as you select.
- **Notes** on a highlight or anywhere on a page. The sidebar lists them all.
- **Tabs and windows**, table of contents, page thumbnails, search, password-protected PDFs, printing.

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
| ⌃⌘H / ⌃⌘U | Highlight / underline (⌃⌘H with nothing selected turns the highlighter on; Esc turns it off) |
| ⇧⌘N | Add a note |
| ⌘F, then Return or ⌘G | Search, next match |
| ⌥⌘G | Go to page |
| ⌃⌘S | Sidebar |
| ⇧⌘H | Recent |

Click a highlight or note to edit it, change its colour or delete it.

## Privacy

Your history and the cover pictures stay in `~/Library/Application Support/Folio`. Covers aren't made for password-protected PDFs.
Remove one book by right-clicking it, or everything with **File → Open Recent → Clear History…**.
The only network use is checking GitHub for updates.

## Good to know

- **Memory** depends on the PDF. Folio uses about 25 MB on the Recent window and 100–270 MB with a 1,000-page text book open. Scanned books
  use more, because macOS's PDF view keeps about 2–3 MB for every scanned page you've looked at. Quitting Folio frees it.
- Saving into a digitally signed PDF can make its signature show as invalid. Folio warns you first.
- It can't edit a PDF's existing text.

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

Folio checks for a new release when it starts and every 6 hours, and offers it on the Recent window. Keep the asset name
`Folio-<version>.zip` and don't mark it as a pre-release: the updater relies on both.
Anyone who can publish a release here can ship an update, so keep release access tight.
