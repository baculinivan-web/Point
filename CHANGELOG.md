# Changelog

## 0.5.6 — Settings Redesign, Side App Icons, MCP Sign-In Gate, and ChatGPT Payload Fix

- Redesigned **Settings**, **Extensions**, **Side App**, and **Default Browser** sections with unified native cards, search, and updated English/Russian localizations.
- Added bundled service icons for all 7 Side App presets (ChatGPT, Claude, Gemini, Linear, Notion, Telegram, Google Translate) with attribution in `docs/side-app-icons.md`, and fixed bundle localization compilation in `scripts/build-app.sh`.
- Added Side App service selection and an optional Remote MCP setup step to onboarding for supported providers (ChatGPT, Gemini, Claude).
- Added an **MCP sign-in gate** before connecting: detects unauthenticated URLs and sign-in pages without false positives on authenticated pages, waits with a top banner inside the Side App pane so the provider's login button stays uncovered, and automatically continues connecting once signed in.
- Fixed empty `{}` `read_tab_content` responses in ChatGPT by renaming the JSON payload key from `content` to `page_text`, sanitizing unpaired UTF-16 surrogates in both JS extraction and Swift JSON serialization, returning explicit `isError` replies on serialization failure, and adding lightweight `OSLog` diagnostics (`Browser` / `mcp`).
- Fixed omnibox z-order so the search overlay and dismiss backdrop always render above an open Side App panel.
- Updated the bundle version to `0.5.6` (`56`).

## 0.5.5 — Side Apps and Remote MCP AI Integration

- Added a configurable full-bleed **Side App** pane toggled via the sidebar header, top tab bar button, or `⌥⌘A`, with all configuration managed cleanly in Settings → Side App (presets for ChatGPT, Gemini, Claude, Telegram, Notion, Google Translate, Linear, or any custom URL).
- Integrated Side Apps with the Point 0.5.0 **Glass Window Frame** and horizontal Top Tab Bar (`Regular` and `Minimal`): opening a Side App automatically enables the glass window frame and 8pt divider with a resizable handle, restoring the previous window frame state on close.
- Added full file download support from Side Apps (`http`/`https`/`blob:`/`data:`, including `<a download>` and `target="_blank" download`).
- Added a built-in **Point MCP Server** (Streamable HTTP / JSON-RPC 2.0 with 12 browser tools for Spaces, folders, tabs, active tab lookup, and cleaned readable page extraction) connected through a zero-telemetry Cloudflare Workers WebSocket relay (`mcp-relay/`) with Keychain-stored 256-bit capability URLs and instant link reset.
- Added one-click Remote MCP auto-connect for ChatGPT, Claude, and Gemini with a translucent Metal connecting overlay, shimmer status text, click-to-reveal, success transition into the chat home page, and actionable guidance on manual fallback or error.
- Updated the bundle version to `0.5.5` (`55`).

## 0.5.0 — Horizontal Tabs, Glass Window Frame, and Native Liquid Glass Polish

- Added optional horizontal tabs alongside the vertical sidebar in Settings → Appearance (Regular two-row and Minimal single-row modes), with full support for pinned tabs, recursive inline nested folders, Split View capsules, Spaces switcher, horizontal drag-and-drop (reorder, split, detach to new window), middle-click close, mouse-wheel horizontal scrolling, keyboard shortcuts (`⌥⌘S`, `⌥⌘←`/`⌥⌘→`, `⌘1`–`⌘9`), and a keyboard-driven All Tabs search popover.
- Added inline `⌘L` / click-to-edit address bar editing in Regular horizontal mode with automatic full-URL selection, search-engine selector, keyboard navigation, and a Liquid Glass suggestions dropdown anchored directly below the address bar.
- Added non-hit-testing Liquid Glass hover preview cards for horizontal tabs showing full page title, HTTPS domain, and live status badges (pinned, audio, camera/mic, sleeping, reload needed).
- Added an optional **Glass Window Frame** mode (Settings → Appearance and View menu) that surrounds the browser page with a Liquid Glass border and rounds all four page corners—including Split View panes separated by a glass gutter and resize pill—plus a *Show Frame When Sidebar Is Hidden* toggle (off by default, leaving page corners sharp when inactive).
- Unified vertical sidebar and horizontal tab controls on native macOS 26 Liquid Glass (`.glassEffect`), including active tabs, all sidebar pinned tab cards, address bars, and dismissible Liquid Glass mini players (hover `×` and context menu), along with dynamic soft scroll fade edges in both tab strips and a new adaptive **Neutral** full-screen panel backdrop (default).
- Made floating-to-pinned sidebar transitions seamless and flicker-free without rebuilding the sidebar or `WKWebViewHost`, synchronized with animated traffic light movement.
- Fixed the macOS traffic lights positioning regression across all layouts, floating/pinned modes, window resizes, focus changes, and fullscreen exits via deterministic `WindowTrafficLightLayout` geometry and AppKit layout observers.
- Updated the bundle version to `0.5.0` (`50`).

## 0.4.0 — Performance, Memory Saver, and Lean Core

- Added automatic tab memory saver modes in Settings → Performance (Balanced: 4 hot background tabs + 10 min sleep with pinned tabs protected; Memory Saver: 2 hot background tabs + 5 min sleep; Off) plus a per-domain keep-awake exclusion list.
- Added unsaved-form protection before idle tab eviction, a 250 ms fail-safe timeout on media-state refresh to prevent stalled content processes from blocking eviction, warning-pressure cold-tab eviction, and immediate WebView teardown when closing windows.
- Added a single pre-warmed spare `WKWebView` pool (cleared under memory pressure) to cut cold tab creation and evicted-tab restore latency nearly in half.
- Made startup non-blocking by moving periodic maintenance and GitHub update checks off the session-restore critical path, moving AdBlock rule reading/decoding off `@MainActor` with a precomputed `rules.sha256` digest, and removing 8.3 MB of unused filter source files from the app bundle.
- Optimized Omnibox responsiveness by keeping `OmniboxHistoryIndex` warm across opens (rebuilt off `@MainActor` only when history changes), adding early-exit + UTF-8 `memmem` search, and avoiding live `/favicon.ico` fetches while typing.
- Fixed SwiftData full-table scans by adding `#Predicate` queries to history title updates, history pruning, and session snapshot reads/writes, and stopped persisting orphaned secondary-window session blobs.
- Eliminated root-level SwiftUI invalidation cascades during page loads, downloads, and sidebar drags by adding equality guards in `webEngineDidChange`, isolating loading/download/navigation/media/drag views, deduplicating `WindowAccessor` reconfiguration, coalescing session saves with a 150 ms debounce, and removing redundant WebExtension tab syncs.
- Made `VideoPictureInPicture` lazy (no eager `document_start` IPC or paused 10 s heartbeat, deduplicated across popup chains), bounded the favicon disk cache as 64×64 PNGs, and automatically pruned stale compiled AdBlock rule lists.
- Removed the built-in AI assistant and MCP server/helper support, cutting over 32% of the codebase and shrinking the app bundle from 37 MB to 26 MB.
- Moved Settings into a reusable browser tab.
- Updated the bundle version to `0.4.0` (`49`).

## 0.3.9 — Tab Switching and Interface Polish

- Added a Ctrl+Tab switcher for recently used tabs in the current space, including pinned tabs and tabs inside collapsed folders. Ctrl+Shift+Tab reverses the selection, releasing Ctrl opens the selected tab, and Escape cancels.
- Enlarged tab close targets and sidebar controls while keeping close buttons free of hover backgrounds.
- Added tab removal animations and clearer hover and press feedback, respecting Reduce Motion.
- Made folder expansion and collapse complete in 180 ms regardless of the number of items.
- Reduced the size and emphasis of sleeping-tab indicators.
- Improved dark favicon readability and suggestion labels, and added space and folder context to open-tab suggestions.
- Added regression coverage for tab-switcher recency, cancellation, reverse cycling, closed candidates, and space and folder handling.
- Updated the bundle version to `0.3.9` (`47`).

## 0.3.2 — Sidebar and Downloads

- Reduced the top sidebar inset in full-screen mode.
- Removed the copy-address toolbar button and updated the assistant icon.
- Moved downloads into a popover without replacing the tab list.
- Added Open File and Show in Finder actions for completed downloads.
- Made the download progress bubble open downloads instead of dismissing itself.
- Updated the bundle version to `0.3.2` (`40`).

## 0.3.0 — Sidebar and Window Polish

- Reworked Settings into an in-window panel with dedicated General, Appearance, Assistant, and Performance sections.
- Added configurable full-screen side-panel backgrounds and made the hidden sidebar reveal only at the screen edge.
- Added tab sleep and wake actions, explicit bookmark saving from tab menus, and removed bookmark actions from favicon clicks.
- Made tabs and folders reorder together with live spacing, removed the insertion line, and made the whole folder row toggle expansion.
- Returned to the most recently used tab after closing the active tab and automatically revealed tabs inside collapsed folders.
- Added regression coverage for recent-tab selection and nested-folder expansion.
- Updated the bundle version to `0.3.0` (`38`).

## 0.2.9 — Bookmarks and Sidebar Refinements

- Added bookmark support with a dedicated sidebar section and page controls.
- Made the sidebar width adjustable and preserved the chosen width between launches.
- Returned OAuth and other external authentication callbacks to their registered apps.
- Updated the bundle version to `0.2.9` (`37`).

## 0.2.8 — Background Update Downloads

- Moved update-download progress and errors into the persistent blue sidebar entry.
- Removed blocking download alerts from every open browser window.
- Kept Finder reveal and manual installation instructions available after download without interrupting browsing.
- Updated the bundle version to `0.2.8` (`36`).

## 0.2.7 — Update Details Test Release

- Published the update-details experience for beta verification from Point 0.2.6.
- Shows a persistent blue update entry at the bottom of the sidebar and rendered release notes in its modal.
- Updated the bundle version to `0.2.7` (`35`).

## 0.2.6 — Update Details

- Added a persistent blue update entry at the bottom of the sidebar.
- Added a release-details modal with rendered GitHub Release notes and an update action.
- Updated the bundle version to `0.2.6` (`34`).

## 0.2.5 — Immediate Manual Check

- Made the explicit Settings update check query GitHub immediately instead of waiting for the daily background-check interval.
- Updated the bundle version to `0.2.5` (`33`).

## 0.2.4 — Update Check Verification

- Published a follow-up beta release to verify manual update detection from Point 0.2.3.
- Updated the bundle version to `0.2.4` (`32`).

## 0.2.3 — Update Check Feedback

- Made the Settings update check show checking, available, up-to-date, recent-check, and failure states.
- Configured the Point GitHub Releases source and version-specific release-notes fallback.
- Updated the bundle version to `0.2.3` (`31`).

## 0.2.2 — Manual Updates

- Added a lightweight GitHub Releases manual-update flow for trusted beta builds: daily checks, native update choices, DMG download and Finder reveal, and one-time versioned release notes after replacement.
- Added a manual update check in Settings.
- Updated the bundle version to `0.2.2` (`30`).

## 0.2.1 — Spaces and Browser Control

- Added Spaces for organizing tabs into named workspaces, with a split-view layout that can show two spaces side by side.
- Kept tab close controls available while a page is loading.
- Added browser-use control for the built-in AI assistant.
- Updated the bundle version to `0.2.1` (`29`).

## 0.2.0 — Chat

- Added a built-in chat that opens beside the page (`⇧⌘A` or the sparkle button in the sidebar), can be hidden, resized by dragging its edge, or detached into its own window.
- Supported providers: Anthropic (Claude), any OpenAI-compatible server, and local models through Ollama — with in-app Ollama detection, one-click install, and model download.
- The chat receives the current page as context by default (toggleable in Settings), searches the web through the browser, reads pages, and opens tabs; chat-opened tabs carry a sparkle badge in the sidebar.
- Added image and file attachments: images go to multimodal models directly, while PDFs and text files are extracted to text so they work on every provider. The attach control reflects whether the selected model can read images.
- Answers render Markdown blocks natively, including tables, lists, headings, quotes, and code.
- Past chats are stored on disk and reachable from the chat menu; links in a reply open in a browser tab.
- Added a context meter that warns as the conversation fills the model's window, with manual and automatic compaction that summarizes older turns and keeps recent ones.
- Added memory that persists across chats: the model can remember, recall, search, and forget notes, and recent memories are carried into every conversation. Clearable from Settings.
- Added tools for capturing a page screenshot, running Python in the app sandbox, listing open tabs, and filing tabs into a named folder.
- The panel is tinted Liquid Glass with a floating composer that the transcript scrolls beneath.
- API keys are stored in the keychain; responses stream live with visible tool activity.
- Added a chat setup step to the welcome tour and a Chat section in Settings.
- Updated the bundle version to `0.2.0` (`28`).

## 0.1.5 — Split View and Default Browser

- Added two-pane split workspaces: drag a sidebar tab onto either half of the page to pair it with the active tab.
- Added a draggable divider that resizes the panes and persists the ratio across launches.
- Both panes stay live and protected from suspension and eviction while the split is on screen.
- Added Point selection as the default browser from Settings, with `http` and `https` handling declared at default rank.
- Updated the bundle version to `0.1.5` (`27`).

## 0.1.4 — Link Previews

- Added Shift-click link previews backed by a live WebKit session, with promotion to a tab without reloading the page.
- Refined preview presentation for pinned and auto-hide sidebars with Liquid Glass controls and framing.
- Added a persistent sidebar hint explaining link previews.
- Updated the bundle version to `0.1.4` (`26`).

## 0.1.3 — Fullscreen Media Stability

- Preserved WebKit's fullscreen view hierarchy during SwiftUI host updates.
- Deferred web view reattachment until fullscreen transitions finish to prevent gray video frames and lost controls.
- Updated the bundle version to `0.1.3` (`25`).

## 0.1.2 — Sidebar and Clipboard Polish

- Added reliable page-address copying to the system clipboard with `⇧⌘C` and a confirmation toast.
- Refined the pinned sidebar into a full-height side region with rounded page-leading corners.
- Preserved the floating glass treatment for the auto-hide sidebar mode.
- Updated the bundle version to `0.1.2` (`24`).

## 0.1.1 — Public Beta

- Added isolated private windows (`⌘⇧N`) without persistent browsing data.
- Migrated session and browsing history to SwiftData with one-time JSON migration.
- Added live transfer of selected tabs to a new regular window without reloading them.
- Added automatic WebKit cache cleanup every seven days and removal of history older than 90 days.
- Added a production release pipeline with Developer ID signing, Hardened Runtime, secure timestamps, Apple notarization, ticket stapling, and Gatekeeper verification.
- Updated the bundle version to `0.1.1` (`23`).

Known limitation: native trackpad swipe is reliable within the current WebKit process history. At the edge of the logical history restored after a restart, Back/Forward buttons and `⌘[`/`⌘]` are guaranteed; swipe behavior may be less predictable.
