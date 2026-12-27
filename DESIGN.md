# Foldmark design and contract

An iPhone Duo browser with notes attached to pages, on-device AI, Siri support and per-site feature bans.

- iOS 27.1 minimum, Xcode 27.1, Swift 6.2 toolchain, `SWIFT_VERSION: "5.0"` language mode for the app
  (so concurrency slips are warnings), FoldCore in Swift 6 mode.
- Bundle ID `com.dg21032.foldmark`. License MPL-2.0. Every file taken from Mozilla keeps its header.
- No analytics, no accounts, no network calls except the pages the person opens, their icons,
  and search suggestions (can be switched off, never in private tabs).
- AI is Apple's on-device model (`FoundationModels`). No server, no API key.

## Layout

| Path | Contents | Owner |
|---|---|---|
| `FoldCore/` | Foundation-only rules and stores, tested on Linux | core |
| `web/` | JS sources, esbuild build, Playwright tests. Output: `App/Resources/foldmark.js` (committed) | web |
| `FoldCore/Sources/FoldCore/Resources/features.json` | Feature ban catalog, read by Swift and by JS tests | web |
| `App/Browser/` | Tabs, WKWebView, content blocking, JS bridge | browser |
| `App/UI/` | SwiftUI views except the assistant view | browser |
| `App/Assistant/` | Foundation Models code and `AssistantView` | assistant |
| `App/Intents/` | App Intents, entities, shortcuts | assistant |
| `project.yml`, `fastlane/`, `.github/`, `UITests/`, `README.md`, `NOTICE.md` | Build and release | release |
| `vendor/mozilla/` | Unmodified upstream files, for reference only, not compiled | nobody |

Only edit files you own. If the contract is wrong, say so in your final report; don't silently change it.

## Paid articles (a hard rule)

Foldmark removes nuisances (cookie banners, newsletter and app-install popups, scroll locks they add). It never
defeats a paywall. When a page declares `isAccessibleForFree: false`, or shows a subscribe/log-in wall over an
article: overlay cleanup and scroll unlocking are off, text extraction uses only text that is visibly rendered, and
`access` is `"paid"`. No UA spoofing, no cookie clearing to reset meters, no archive links.
Block rules never target subscription dialogs.

## JS contract (`App/Resources/foldmark.js`)

One IIFE, injected at document start, main frame only, in `WKContentWorld.world(name: "Foldmark")`, so pages can't see
or call it. It defines `globalThis.Foldmark`. Messages go to `webkit.messageHandlers.foldmark.postMessage(obj)`.
Everything returned must be plain JSON. Styles use constructable stylesheets (`adoptedStyleSheets`), which CSP allows.

```ts
type Anchor = { exact: string, prefix: string, suffix: string }        // text quote; prefix/suffix up to 32 chars
type RuleConfig = {
  hide: string[],                                   // CSS selectors, each validated on its own
  hideContaining: { scope: string, pattern: string }[], // hide `scope` elements whose innerText matches the regex (flags "iu")
  blockPaths: { id: string, pattern: string, redirectTo: string | null }[], // regex on pathname+search
  stopAutoplay: boolean, endInfiniteScroll: boolean, cleanOverlays: boolean
}
Foldmark.rules.set(config: RuleConfig): void        // idempotent; also re-checks on SPA navigation
Foldmark.page.extract(): Article                    // synchronous
Foldmark.highlights.selectionAnchor(): Anchor | null
Foldmark.highlights.render(items: {id: string, anchor: Anchor, color: string}[]): string[] // returns ids NOT found
Foldmark.highlights.scrollTo(id: string): boolean
Foldmark.picker.start(): void ; Foldmark.picker.stop(): void
Foldmark.page.outline(): { selector: string, label: string, text: string }[] // max 40 visible blocks
type Article = { url, title, byline, siteName, lang, excerpt, text, html: string,
                 wordCount: number, isArticle: boolean, access: "free"|"paid"|"unknown" }
```
Messages: `{type:"pathBlocked", id, path, redirectTo}`, `{type:"highlightTapped", id}`,
`{type:"elementPicked", selector, label}`, `{type:"pickerCancelled"}`, `{type:"feedEnded"}`,
`{type:"urlChanged", url}` (SPA navigation).
The initial config is injected by Swift as a second script: `Foldmark.rules.set({...})`.
Colors: yellow, green, blue, pink.

## features.json

```json
{ "version": 1,
  "sites": [ { "id": "youtube", "name": "YouTube", "symbol": "play.rectangle", "hosts": ["youtube.com"],
    "features": [ { "id": "youtube.shorts", "name": "Shorts", "detail": "Shelf, tab and player",
      "defaultBanned": true, "hide": ["ytm-reel-shelf-renderer"],
      "hideContaining": [ { "scope": "ytm-rich-section-renderer", "pattern": "^Shorts\\b" } ],
      "blockPaths": [ { "pattern": "^/shorts(/|$)", "redirectTo": null } ] } ] } ],
  "global": [ { "id": "global.autoplay", "name": "Autoplay", "detail": "...", "symbol": "...", "defaultBanned": true } ] }
```
Global ids are exactly `global.autoplay`, `global.infiniteScroll`, `global.overlays`. Hosts match the host and subdomains.

## FoldCore contract (all `public`; value types are `Codable, Hashable, Sendable` where sensible)

```swift
struct PageKey: Hashable, Codable, Sendable { let value: String; init?(_ url: URL) }
// http(s) only. Lowercase host, drop www./m./mobile./amp. prefix, default port, fragment, trailing slash and
// tracking params (utm_*, fbclid, gclid, igshid, si on youtube, ref_src...). Sort the rest. Keep meaningful params (?v=, ?id=).

enum HighlightColor: String, Codable, CaseIterable, Sendable { case yellow, green, blue, pink }
struct TextAnchor: Codable, Hashable, Sendable { var exact, prefix, suffix: String; init(exact:prefix:suffix:) }
struct Note: Identifiable, Codable, Hashable, Sendable {
  let id: UUID; let pageKey: PageKey; var pageURL: URL; var pageTitle: String
  var text: String; var anchor: TextAnchor?; var color: HighlightColor; let createdAt: Date; var updatedAt: Date }
struct NotedPage: Identifiable, Hashable, Sendable { var id: String; let key: PageKey; let url: URL; let title: String; let notes: [Note]; let updatedAt: Date }

@MainActor @Observable final class NoteStore {
  init(fileURL: URL?)            // nil = memory only
  private(set) var notes: [Note] // newest first
  private(set) var saveError: String?
  func notes(for key: PageKey) -> [Note]
  @discardableResult func add(text: String, url: URL, title: String, anchor: TextAnchor?, color: HighlightColor) -> Note?  // nil when url has no key
  func update(_ id: UUID, text: String, color: HighlightColor)
  func delete(_ id: UUID); func restore(_ note: Note)
  func search(_ query: String) -> [Note]   // case and diacritic insensitive, all words must match
  var pages: [NotedPage] { get }
  func markdown(for notes: [Note]) -> String }
// Atomic JSON writes. An unreadable file is renamed aside, never overwritten.

struct SiteFeature: Identifiable, Decodable, Hashable, Sendable { id, name, detail: String; defaultBanned: Bool; hide: [String]; hideContaining: [TextRule]; blockPaths: [PathRule] }
struct TextRule { scope, pattern: String }  struct PathRule { pattern: String; redirectTo: String? }
struct Site: Identifiable, Decodable, Hashable, Sendable { id, name, symbol: String; hosts: [String]; features: [SiteFeature] }
struct GlobalFeature: Identifiable, Decodable, Hashable, Sendable { id, name, detail, symbol: String; defaultBanned: Bool }
struct FeatureCatalog: Decodable, Sendable { let sites: [Site]; let global: [GlobalFeature]; static let shared: FeatureCatalog; func site(for host: String) -> Site? }

struct CustomRule: Identifiable, Codable, Hashable, Sendable { let id: UUID; let host: String; let selector: String; let label: String }
struct RuleConfig: Codable, Hashable, Sendable { // encodes exactly to the JS RuleConfig
  var hide: [String]; var hideContaining: [TextRule]; var blockPaths: [BlockedPath]
  var stopAutoplay, endInfiniteScroll, cleanOverlays: Bool
  struct BlockedPath { id: String; pattern: String; redirectTo: String? }  var json: String { get } } // safe to embed in a script: escapes <, >, U+2028/9
enum PageVerdict: Hashable, Sendable { case allow, siteBlocked(host: String), featureBlocked(id: String, name: String, redirectTo: URL?) }

@MainActor @Observable final class FeatureStore {
  init(fileURL: URL?, catalog: FeatureCatalog = .shared)
  let catalog: FeatureCatalog
  static let loosenDelay: TimeInterval  // 20 s
  var delaysLoosening: Bool (default true, persisted)
  func isBanned(_ featureID: String) -> Bool
  func setBanned(_ banned: Bool, featureID: String)
  private(set) var blockedHosts: [String]; func blockHost(_ host: String); func unblockHost(_ host: String)
  private(set) var customRules: [CustomRule]; func addRule(selector: String, label: String, host: String); func removeRule(_ id: UUID)
  private(set) var pausedHosts: Set<String>; func setPaused(_ paused: Bool, host: String)  // in memory only; pausing turns off hiding, never blocking
  func config(for url: URL?) -> RuleConfig
  func verdict(for url: URL) -> PageVerdict
  private(set) var revision: Int }         // bumps on every change
// Stores only differences from the catalog's defaults, so later catalog updates still apply.

enum AddressParser { static func destination(for input: String, search: SearchEngine) -> URL? }   // URL, bare domain, localhost, IP, or a search
enum SearchEngine: String, CaseIterable, Codable, Sendable, Identifiable { case duckDuckGo, google, kagi, ecosia; var name; func url(for query: String) -> URL }

struct VisitedPage: Identifiable, Codable, Hashable, Sendable { let id: UUID; let url: URL; var title: String; var date: Date }
@MainActor @Observable final class LibraryStore { init(fileURL: URL?)
  private(set) var history: [VisitedPage]   // newest first, max 2000, one entry per PageKey per day
  private(set) var bookmarks: [VisitedPage]
  func recordVisit(url: URL, title: String); func clearHistory(); func deleteHistory(_ id: UUID)
  func isBookmarked(_ url: URL) -> Bool; func toggleBookmark(url: URL, title: String)
  func suggestions(for query: String, limit: Int) -> [VisitedPage] }

struct Article: Codable, Hashable, Sendable { url, title, byline, siteName, lang, excerpt, text, html: String; wordCount: Int; isArticle: Bool; access: Access; enum Access: String { free, paid, unknown } }
enum TextChunker { static func chunks(_ text: String, maxCharacters: Int) -> [String] } // paragraph, then sentence, then hard split; loses no text
enum QuoteVerifier { static func find(_ quote: String, in text: String) -> String? }     // exact source wording, tolerant of case, whitespace and quote/dash style; nil if absent or under 3 words
struct SavedTab: Codable, Hashable, Sendable { let id: UUID; var url: URL; var title: String }
struct TabSession: Codable, Sendable { var tabs: [SavedTab]; var selected: UUID? }
enum ReaderDocument { static func html(for article: Article) -> String }  // full HTML doc with a CSP meta (default-src 'none'; img-src https: data:; style-src 'unsafe-inline'), escaped title/byline, light and dark
```

## App contract (`@MainActor`)

```swift
@Observable final class AppModel { static let shared: AppModel   // intents and UI use the same one
  let notes: NoteStore; let features: FeatureStore; let library: LibraryStore; let tabs: TabStore; let assistant: PageAssistant
  var panel: Panel?          // enum Panel: String, CaseIterable, Identifiable { case notes, assistant, focus }
  var noteDraft: NoteDraft?  // struct NoteDraft: Identifiable { let id = UUID(); var anchor: TextAnchor?; let url: URL; let title: String }
  var searchEngine: SearchEngine; static let isDemo: Bool  // launch argument -demo: in-memory stores, bundled sample page
  func open(_ url: URL, inNewTab: Bool) }
@Observable final class TabStore { private(set) var tabs: [BrowserTab]; var selectedID: UUID; var selected: BrowserTab
  func newTab(url: URL?, isPrivate: Bool, select: Bool) -> BrowserTab; func close(_ id: UUID); func select(_ id: UUID); func reopenLast() }
@Observable final class BrowserTab: NSObject, Identifiable { let id: UUID; let isPrivate: Bool; let webView: WKWebView
  private(set) var url: URL?; title: String; isLoading: Bool; progress: Double; canGoBack; canGoForward
  private(set) var verdict: PageVerdict  // != .allow shows a native block screen instead of the page
  private(set) var error: PageError?     // struct PageError { message: String; url: URL? }
  private(set) var article: Article?     // set after load, nil while loading
  var isReading: Bool                    // reader mode
  private(set) var missingHighlights: Set<UUID>; private(set) var isPicking: Bool
  func load(_ url: URL); reload(); stop(); goBack(); goForward()
  func extractArticle() async -> Article?; func selectionAnchor() async -> TextAnchor?; func pageOutline() async -> [PageBlock]
  func scrollToHighlight(_ id: UUID); func startPicking(); func stopPicking(); func refreshHighlights(); func applyFeatureRules() }
struct PageBlock: Codable, Hashable, Sendable { let selector, label, text: String }

@Observable final class PageAssistant { var availability: AssistantAvailability  // enum: ready, unavailable(String)
  func summary(of article: Article, style: SummaryStyle) -> AsyncThrowingStream<String, Error> // yields the full text so far
  func answer(_ question: String, about article: Article, history: [Exchange]) -> AsyncThrowingStream<String, Error>
  func biasReport(for article: Article) async throws -> BiasReport
  func blocksToHide(_ request: String, in blocks: [PageBlock]) async throws -> [PageBlock] }
struct AssistantView: View { init(tab: BrowserTab) }   // the whole assistant panel
```
`AssistantView` reads `AppModel.shared` from `@Environment(AppModel.self)`.

## iPhone Duo behavior

- `horizontalSizeClass == .regular` (inner display): `ArrangementView` with the page as primary (layout ratio 0.62) and
  the panel as secondary, `.arrangementViewStyle(.split)`. With no panel open, just the page.
- Compact (outer display): the panel is a sheet with medium and large detents and background interaction at medium.
- Use system bars only (`NavigationStack` + `.toolbar`), so the outer display can move them to the side. Every item has a
  title and a symbol. Back and Forward get `.visibilityPriority(.high)`. Secondary actions go in `ToolbarOverflowMenu`.
- A tab's WKWebView belongs to `BrowserTab` and is re-parented, never recreated, when the phone opens or closes.
- No screen-size checks, no idiom checks. Dynamic Type and VoiceOver labels everywhere.

## Look

Paper and ink. Tint is ink blue in light mode and pale blue in dark mode (asset `AccentColor`). Highlighter yellow (asset
`Highlighter`) marks only notes and highlights. System font, `.serif` design for article titles and the start page wordmark.
System Liquid Glass bars untouched; no custom gradients, no sparkles icon, no purple. Short plain copy, sentence case.
