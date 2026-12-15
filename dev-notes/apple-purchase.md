# VesperTV subscription on the App Store builds

Owner, 2026-12-15: "free trials and subscriptions". Only the App Store builds on
iPhone, iPad and Apple TV (`kAppStoreBinary` + `isAppleTv` / `isIosTarget`:
`AppPurchase.required`). Android, Windows, Linux and Mac never ask for money and
never run any of this.

## Products (App Store Connect, the owner's job)

- `app.vespertv.player.yearly`: auto-renewable subscription, one subscription
  group, with a 7-day **free trial** as its introductory offer.
- `app.vespertv.player.lifetime`: non-consumable.
- Universal purchase: iPhone, iPad and Apple TV share the bundle id
  `app.vespertv.player`, so one purchase covers all of them.
- The In-App Purchase capability is on the App ID by default (no entitlement
  key needed in `Runner.entitlements`).

## What is gated

Setup stays open: the welcome, adding a playlist, browsing, Settings, the
walkthrough. A **video opening** needs the trial, the subscription or Lifetime:
the gate is in `openDesktopStream` (lib/services/desktop_stream_setup.dart),
which every Apple video goes through (mpv and AetherEngine, full screen,
preview, mini player, Multiview, catch-up, recovery). Trailers
(`playlistId == 'trailer'`) stay open. A refused video stops its player and
opens the paywall once (`AppPurchase.askToSubscribe`).

Not gated: V-Musik fed by a V-Musik server (its own audio player). Say if it
should be.

## How

- Swift `VesperPurchase` in both runners' AppDelegate.swift (channel
  `vespertv/purchase`), StoreKit 2, no server, no plugin (`in_app_purchase` has
  no tvOS support): `entitlement` (Transaction.currentEntitlements, verified,
  not revoked, not expired), `products` (displayPrice, period, and the free
  trial only while `isEligibleForIntroOffer`), `buy`, `restore`
  (AppStore.sync), `manage` (AppStore.showManageSubscriptions on iPhone / iPad;
  Apple TV has none, the page says where it is). Transaction.updates are
  finished and sent to Dart as `changed`.
- Dart `AppPurchase` (lib/services/app_purchase.dart): asks at start, on
  return to the app and on `changed`. The last answer is kept in
  `vesper_purchase_state` (device-only, in `_transferSkipPrefixes`: never
  transferred, synced or backed up), so a launch with no network keeps
  working: Lifetime for good, a subscription until its end date + 3 days.
  An answer from StoreKit always replaces the kept one. With nothing known
  yet the gate waits up to 6 s for StoreKit's first answer.
- Paywall `PaywallScreen` (lib/screens/purchase/paywall_screen.dart): glass on
  the Settings backdrop, Up / Down through the buttons (Left / Right in the
  links row), Back closes it. Price, period and the trial line come from
  StoreKit, never the app. Restore Purchases, Manage subscription, Terms of Use
  (Apple's standard EULA) and the privacy policy (vespertv.app/privacy.html):
  iPhone opens them, Apple TV shows a code to scan. The renewal disclosure
  App Review 3.1.2 asks for is at the bottom.
- Entry points: the gate, Settings > Help > VesperTV subscription (subtitle =
  the status), the walkthrough's last page (a line + Subscription button while
  nothing is owned).

## Checked / not checked

- analyze, the full suite, `test/app_purchase_test.dart` (fake StoreKit:
  gate, cache, offline, grace, paywall focus / buy / restore),
  `tools/appstore/check_apple_path.sh`.
- Swift is compiled only by the iOS / tvOS CI. Never run against StoreKit yet:
  needs the products in App Store Connect (or a StoreKit configuration file
  in Xcode) and a TestFlight / sandbox account.
- Wording: the app is never called free on Apple; only "free trial" (Apple's
  own term for the introductory offer).
