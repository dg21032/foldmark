# Foldmark

An iPhone Duo browser. Notes stay attached to the pages they came from. Apple's on-device model
answers questions about a page. You can ban features on sites you choose, such as Shorts or
autoplay, and remove cookie banners and newsletter popups.

Foldmark does not defeat paywalls. When a page is a paid article, it leaves the page alone.

## What it is built from

- [Mozilla firefox-ios](https://github.com/mozilla-mobile/firefox-ios) (MPL-2.0), the upstream files in `vendor/mozilla/`, pinned in `vendor/mozilla/UPSTREAM_COMMIT`
- WebKit, through `WKWebView`
- Readability and DOMPurify, for reader mode and clean HTML
- EasyList, as a content blocking list
- Apple's `FoundationModels` framework, for the on-device assistant

See [NOTICE.md](NOTICE.md) for the licenses and [PRIVACY.md](PRIVACY.md) for what the app stores.

## How to build

Foldmark needs Xcode 27.1 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
export BUNDLE_ID=com.dg21032.foldmark TEAM_ID=YOURTEAMID
brew install xcodegen
xcodegen
open Foldmark.xcodeproj
```

The web bundle `App/Resources/foldmark.js` is built from `web/` and committed. After changing `web/`, run
`npm ci && npm run build` in `web/`.

FoldCore's tests run on Linux with `swift test --package-path FoldCore`.

## CI

- `ci.yml` runs on pushes to `main` and on pull requests. It runs the web tests and checks that the committed
  bundle is current, runs the FoldCore tests in a Swift container, builds the app for the simulator, and runs
  the UI tests. The UI tests are allowed to fail, and their log and screenshots are saved as artifacts.
- `testflight.yml` runs when the `testflight` branch is pushed. It signs the app and uploads it to TestFlight.

## One-time TestFlight setup

1. In App Store Connect, create an app with bundle ID `com.dg21032.foldmark`. The first upload needs the
   record to exist.
2. In the repository's Settings, add three Actions secrets: `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_KEY_P8`
   (the App Store Connect API key, its ID, its issuer ID and the `.p8` file's contents).
3. Push to the `testflight` branch, or run the TestFlight workflow from the Actions tab.

The signing certificates and profiles live on the `signing` branch, encrypted with a password derived from
the `.p8` key. Because this repository is public, that branch is public too, so the encryption is what keeps
the signing files private.

## Limits

- Paywalls are respected. Foldmark removes nuisances only, never a subscription wall.
- Site rules can break when a site changes its markup. Turning a feature off in the focus panel is always possible.
- The assistant needs Apple Intelligence, on a device and in a language it supports.
- Being the default browser needs Apple's `com.apple.developer.web-browser` entitlement. Foldmark does not
  declare web links, so it is not offered as the default browser.
