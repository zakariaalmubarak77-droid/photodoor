# PhotoDoor — notes for coding agents

PhotoDoor is the owner's private iPhone app (SwiftUI, iOS 16+). The whole UI is Arabic and right-to-left.
The owner is not a programmer: explain what you changed in short, simple Arabic lines.

## Build (there is no Mac)
- Every push to `main` runs `.github/workflows/build.yml` on a macOS runner.
- XcodeGen generates the Xcode project from `project.yml`; do not commit an `.xcodeproj`.
- `xcodebuild` makes an UNSIGNED build. Never add code signing, teams or provisioning.
- The result is published to the `dist` branch as `PhotoDoor.ipa`. The owner installs it through an IPA-signing store.
- The same workflow launches the app on an iOS simulator with `-shot <screen>` and saves screenshots to `dist/shots/`.
  Use them to check your work. Add `-dark` to a screen name for dark mode (`home-dark`). The simulator cannot grant
  photo access, so in shot mode the library, albums and picker show drawn stand-in photos (`GridSource.mock`).
- After every push, check that the workflow passed before telling the owner a version is ready.
- Bump `CFBundleShortVersionString` / `CFBundleVersion` in `project.yml` for each version given to the owner.

## What is where
- `Sources/App.swift` — app entry, navigation state (`AppState`), floating bottom bar, screenshot hook (`Shot`).
- `Sources/Theme.swift` — colours (light + dark, one accent `#B128C7`) and shared UI pieces.
- `Sources/Art.swift` — preview pictures drawn in code (before/after cards, stand-in photos). No bundled images.
- `Sources/Home.swift` — home screen (top tabs: photos, AI, my works), tool catalogue (`AITool`, `LocalTool`, `Catalog`),
  search / new / see-all sheets, settings, text-to-image screen.
- `Sources/Library.swift` — photo library, albums, month sections, photo picker.
- `Sources/Assets.xcassets` — app icon only.
- `Sources/Chat.swift` — AI chat tab: a real conversation with memory (v15.5). Each turn goes to a text LLM
  "brain" (`AIModel.brainModels`, tried in order: Gemini/GPT/Claude via Picsart's `generateText`-style
  `PicsartClient.text(...)`) that sees the WHOLE chat, replies in the user's language, and returns JSON
  `{reply, action: edit|draw|none, image_prompt}`. The app shows `reply`, then for edit/draw runs the image
  model with the brain's self-contained English `image_prompt`; "none" is pure talk (no image, only the cheap
  text call). Graceful fallback: if no text model is enabled on the account (brain throws), `brainDisabled` is
  set and the chat reverts to the old direct behavior (edit the attached photo, or draw if none) — so the tab
  always works. `currentURL` caches the uploaded photo URL so the brain and the edit share one upload; it is
  cleared after each result (the new image re-uploads when next needed). `PicsartClient.uploadURL` / `.image`
  (edit/draw from URLs, no re-upload) / `.text` are the new entry points.
- `Sources/EditorScreen.swift` — the editor (AI, adjust, filters, crop, background, text, draw, frame).
- `Sources/Filters.swift` — on-device image tools (Core Image, Vision).
- `Sources/AI.swift` — Picsart API Platform client and model list with prices.
- `Sources/Seal.swift` — values that must not be readable in the app file (relay URL, relay code, Wi-Fi PIN,
  Keychain service names). Stored as scrambled bytes and unscrambled at runtime, so `strings` or an AI reading the
  IPA finds none of them. Change one with `python3 tools/seal.py <salt> "<value>"` (key must match `Seal.k`).
- `Sources/Works.swift` — history of produced images and the spending counter.
- `Sources/Server.swift`, `Web.swift`, `KeepAlive.swift` — a small HTTP server on port 8080 that lets the owner's
  own laptop browse the phone's photos over home Wi-Fi (PIN 665858). On from the first launch (`LaptopShare`), with a
  switch in Settings. Request handling talks to a `Conn` protocol (not NWConnection directly), so the exact same
  handler serves both the Wi-Fi listener (`NWConn`) and the internet relay (`RelayConn`). The gallery's fetch paths
  are RELATIVE so the same page works at `/` (Wi-Fi) and at `/d/<id>/` (relay).
- `Sources/RemoteShare.swift` — "صوري خارج البيت": reach the phone's photos over the internet, not just home Wi-Fi.
  The phone keeps ONE outgoing WebSocket (`RelayAgent`) to a relay the owner hosts for free; the relay forwards each
  laptop request over it, and `PhotoServer.handleRelay` runs the normal handler and streams the reply back. Stateless:
  a device token is an HMAC the relay re-derives, so it survives restarts. The owner wants to ONLY install the app on
  each phone — so the server URL + code are BAKED IN (`RemoteShare.bakedURL` / `bakedCode`, kept in step with
  `render.yaml`'s service name) and also stored in the iCloud Keychain, so a URL typed on one phone follows the rest.
  Remote sharing is ON by default; each phone auto-pairs itself on launch (`POST /api/pair`, retried until the relay is
  up) with no taps. There is NO remote UI: the owner asked (v15.1) for nothing about servers or connections in the app,
  so Settings shows only the appearance card (plus the key card when no key). The whole feature runs silently from the
  baked URL + iCloud-synced config; `RelayAgent.start()` is wired in `App.swift`'s `LaptopShare.apply()`, not from a toggle.
  If Render ever assigns a different subdomain, change `RemoteShare.bakedURL` (+ `render.yaml` name) and rebuild — do not
  add a settings field back unless the owner asks. The device name shown on the laptop defaults to `UIDevice.current.name`.
  Requests over the relay carry `X-PD-Relay: 1` (relay-set, so already authorised) and hide the Wi-Fi device scanner.
  No Bonjour anywhere, still.
- `Remote/relay/` — the relay server (Python/aiohttp), its `requirements.txt`, and `test_relay.py` (a no-Mac
  end-to-end tunnel test with a mock phone agent). `render.yaml` at the repo root deploys it free on Render;
  `Remote/تشغيل-الخادم.md` is the owner's one-time setup guide. The relay keeps no photos and no database.
- NEVER add Bonjour (`NWListener.service`, `NWBrowser`, `NSBonjourServices`): that is what makes iOS
  ask for local-network access, and the owner wants only the photo question. A plain listener needs no permission.
  The laptop page (`Web.gallery`) has tabs all / photos / videos / hidden, and a device menu: the browser scans the
  /24 subnet for `GET /who` (open, CORS) to list every phone running PhotoDoor. Recently-deleted photos are not
  reachable by any iOS app.
  Selection on the laptop page: drag with the right mouse button (or left while "تحديد" is on) draws a box, Shift+click selects a range,
  Ctrl+click toggles one, plus select-all and select-month. "تنزيل المحدد" posts the ids to `POST /api/zip` and downloads one streamed
  ZIP from `/zip?job=` (`Sources/Zip.swift`, stored entries, ZIP64 when needed). `/?k=<pin>` logs the browser in.
  `-shot <screen> -servertest` starts the server with drawn stand-in photos; the workflow tests the page and the ZIP with it.

## ZaCam (second app, same repo)
- Target `ZaCam` in `project.yml`, code in `ZaCam/`, bundle id `com.zakaria.zacam`, published to `dist` as `ZaCam.ipa`.
- On-phone video recorder (rebuilt 20 Dec 2026, was a laptop-streamed camera before). No server, no Bonjour, no laptop page.
- `Recorder` (Camera.swift): AVCaptureSession + AVCaptureMovieFileOutput, video only (NO audio, no torch/flash), front/back,
  quality 4K/1080p/720p. Records to a temp .mov, then saves to the Photos library (add-only permission). On background it
  stops and saves so nothing is lost.
- `ZaCamApp.swift`: setup screen (live preview, pick camera/quality, a 3x2 grid of covers, a code lock row, big
  "ابدأ التسجيل"). Recording only starts when the owner presses record. The cover is ONE enum `Cover`
  (black, battery, clock, picture, game, web), saved in UserDefaults `zacamCover`. Only `.black` sets brightness 0;
  the disguises (`BatteryDisguise` dead-battery screen, `ClockDisguise` nightstand clock) stay visible.
  Games (`Game.swift`): bubbles (tap) and 2048 (swipe), picked with `gameKind`. In-app browser (`Browse.swift`,
  WKWebView over the still-recording preview — leaving the app for Safari/Facebook makes iOS stop the camera).
  Ordinary touches NEVER show the camera picture (owner asked, 2.3). `GestureLayer` sends single-finger taps/swipes to
  the game and the 3-finger triple tap to `requestStop()`; the browser carries the same 3-finger gesture on its web view.
  Code lock (2.5): a 4-digit code in UserDefaults `zacamPin`; when set, `requestStop()` shows `PinPad` and only the right
  code stops, saves to Photos and `exit(0)`s. Wrong code or "إلغاء" goes back to the cover, still recording.
  iOS still shows the green camera dot and stops the camera when locked.
- `-shot setup|cover|battery|clock|image|game|g2048|web|pin|controls|saved|denied` drives the workflow screenshots; `-demo`/simulator skip the real camera.
- CamRoot keeps ONE `CameraPreview` mounted for setup/cover/controls (the cover view draws black or the picture on top); removing the preview when switching to the black cover was interrupting the 4K recording after a few frames (fixed 2.2). Background no longer force-stops; iOS stops the camera itself and the delegate saves.

## Picsart API
- Local photos are first uploaded to `https://upload.picsart.com/v2/files` (multipart: `file`, `type=editing-temp`,
  `Authorization: Bearer <key>`); the returned URL goes into `imageUrls`. Data URIs are rejected by the API.
- Models run through `POST https://api.picsart.com/workflows/v1/models/submit`, then poll `/{id}/result`.
- Body shape: `{"params": {"model": "<id>", "params": {...}}}`. Cost comes back in `response.usage.credits` (USD).
- Verified working: `picsart-sod-v8-2` (remove background). Others are wired from the official SDK types but not all were tested.
- The API key is kept in the Keychain, SYNCED through the owner's iCloud (kSecAttrSynchronizable) so it follows all his phones and survives reinstalls — he enters it once, ever. An older phone-only key is migrated to the synced one on load. Never hard-code, log or commit a key.
- The owner asked (v15.2–15.3) for the phone app to be a PURE photo editor that shows NOTHING technical: no key, no code, no laptop, no balance, no "contact developer" address. Settings shows ONLY the appearance card (المظهر) + the version line. There is no key card, no hidden long-press editor, no keyBanner on the home/AI screens, and no spend/laptop/account cards anywhere (the old `spendCard`/`laptopCard` dead code was deleted in 15.3). He manages the key entirely from the LAPTOP page: the gallery header has a «🔑 المفتاح» button → `/key` (Wi-Fi) or `/d/<id>/key` (relay), a small page served by `PhotoServer` (`Web.keyPage`). It calls `GET /api/keystatus` (returns only `{set, hint}` with a masked `••••<last4>` — never the key) and `POST /api/setkey` (body = the key, saved via `KeyStore.save`, so it iCloud-syncs to all phones). Write-only: the key is never sent back to the laptop. Over the relay the key transits the relay process (TLS, not logged) — acceptable for his private use.
- EVERY AI failure the phone can show — no key, bad key (401/403), no credit (402), rejected request, timeout, network, unparseable reply, upload/download error — is collapsed to the single message «تواصل مع المطوّر.» (one constant string in AI.swift, Chat.swift, EditorScreen.swift, Home.swift text-to-image). No API codes, no Picsart name, no raw `detail`, no contact method. The owner (v15.3): if credit runs out or anything fails, the user should see only "contact the developer" with no further info. When the balance runs out he just recharges on Picsart — the SAME key keeps working; the key only changes if he regenerates it. Do NOT reintroduce any specific error text or key/laptop hint in the app unless he asks.

## Design
- Light, white, roomy; a single accent colour; tiles `#F4F4F6`; corners 20. Dark mode must keep working (Settings ← المظهر).
- The editor is always dark around the photo.
- Home cards open the editor through a start code (`panel:`, `ai:`, `frame:`, `filter:`, `effect:`, `backdrop:`, `bgop:`),
  see `EditorView.loadImage`. Other codes (`camera`, `collage`, `catalog:<section>`, `canvas:<backdrop>[:WxH]`) are handled in `AppState.launch`.
- Filters and effects replace each other (`applyLook` in the editor keeps the photo as it was before any filter); they must never stack.
- Ready backgrounds (`Backdrop` in `Filters.swift`), effects (`FX.effects`) and the collage maker (`FX.collage`) run on the phone, free.

## Privacy of the app file (owner asked, v15.7)
- If someone gets `PhotoDoor.ipa` and unpacks it (or hands it to an AI), it must not reveal the owner's name, the
  relay server or any code. So: NEVER put the relay URL, the codes/PINs, the owner's name or the Keychain service names
  as plain string literals in `Sources/` — read them from `Seal`. Info.plist texts stay neutral (no laptop/relay words).
  The Release build strips all symbols (project.yml `configs: Release`). The Picsart key is never in the app (Keychain).
- The bundle id still contains the owner's name (`com.zakaria.photodoor`); changing it makes a new app and the Picsart
  key must be entered again from the laptop, so it was kept on purpose. Only change it if the owner asks.
- The GitHub repository must be PRIVATE (it holds the plain values in AGENTS.md, render.yaml, Remote/ and history).
  Private repos get limited free macOS build minutes (~18 min per build), so group changes into few versions.
- Check after a build: unzip the IPA from `dist` and run `strings` on `Payload/PhotoDoor.app/PhotoDoor`; it must not
  contain the relay host, the code, or the owner's name.

## Rules
- Keep Arabic text and RTL layout. Month names: يناير … ديسمبر.
- Do not remove existing features unless the owner asks.
- The owner asked (v14) not to see any price, cost or spending anywhere in the app. `PriceTag` draws nothing; do not bring prices back unless he asks.
- The app is for the owner's own phone only; do not add accounts, analytics, ads or subscriptions.
