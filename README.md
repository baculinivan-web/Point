<h1 align="center">Point · Get the <img src="docs/images/chrome-wordmark.svg" width="116" height="28" alt="chrome"> out of the way</h1>

<p align="center">A native Mac browser with a sidebar that gets out of the way.</p>

<p align="center">
  <a href="https://github.com/baculinivan-web/Point/releases/latest/download/Point.dmg"><strong>Download for Mac</strong></a>
  · <a href="https://baculinivan-web.github.io/point-browser-landing/">Website</a>
  · <a href="https://github.com/baculinivan-web/Point/releases">What’s new</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-26%2B-3167b5" alt="macOS 26 or later">
  <img src="https://img.shields.io/badge/Apple%20silicon-3167b5" alt="Apple silicon">
  <a href="https://github.com/baculinivan-web/Point/releases/latest"><img src="https://img.shields.io/github/v/release/baculinivan-web/Point?label=release&amp;color=3167b5" alt="Latest Point release"></a>
  <a href="https://github.com/baculinivan-web/Point/releases"><img src="https://img.shields.io/github/downloads/baculinivan-web/Point/total?label=release%20downloads&amp;color=3167b5" alt="Total GitHub release asset downloads" title="Downloads of all GitHub release assets"></a>
</p>

<p align="center">
  <img src="docs/images/point-overview.webp" width="720" alt="Point on a MacBook, with a translucent sidebar showing pinned sites, tab folders, and open pages.">
</p>

## Make room for the web

- **Keep your tabs close.** Pin your favorite sites, group tabs in folders, and find any open page with tab search. Prefer tabs across the top? Switch in Settings → Appearance.
- **Work side by side.** Open two pages in Split View, or keep a favorite service like Notion, Telegram, or Google Translate in the Side App panel.
- **Browse with fewer interruptions.** Ad blocking is on by default. Private windows keep browsing data separate, and compatible extensions can be installed from the Chrome Web Store. [Extension compatibility and setup](docs/EXTENSIONS.md).

## Get started

Open `Point.dmg`, drag Point into Applications, and launch it from there. Press <kbd>⌘</kbd> <kbd>T</kbd> to start a new tab, then enter a URL or search the web.

## For developers

Point is built with SwiftUI and WebKit. Run `make run` to build and launch the app, or `make test` to run the tests.

[![146 Swift tests in the v0.5.6 release](https://img.shields.io/badge/v0.5.6%20tests-146-3167b5)](https://github.com/baculinivan-web/Point/releases/tag/v0.5.6#verification)

[Technical documentation](docs/TECHNICAL_DOCUMENTATION.md) · [Product vision](docs/PRODUCT_VISION.md) · [Ad-block filter sources and licenses](Sources/BrowserEngine/Resources/AdBlock)
