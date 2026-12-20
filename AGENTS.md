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
- `Sources/Chat.swift` — AI chat tab: type a request, it draws (no photo attached) or edits the attached photo, and each result becomes the photo for the next request.
- `Sources/EditorScreen.swift` — the editor (AI, adjust, filters, crop, background, text, draw, frame).
- `Sources/Filters.swift` — on-device image tools (Core Image, Vision).
- `Sources/AI.swift` — Picsart API Platform client and model list with prices.
- `Sources/Works.swift` — history of produced images and the spending counter.
- `Sources/Server.swift`, `Web.swift`, `KeepAlive.swift` — a small HTTP server on port 8080 that lets the owner's
  own laptop browse the phone's photos over home Wi-Fi (PIN 665858). On from the first launch (`LaptopShare`), with a
  switch in Settings. NEVER add Bonjour (`NWListener.service`, `NWBrowser`, `NSBonjourServices`): that is what makes iOS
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
- Turns a phone into a camera watched from the laptop: server on port 8081 (plain NWListener, no Bonjour), same PIN 665858
  (cookie `zc`, or open `/?k=<pin>`). Routes: `/who` (open), `/`, `/status`, `/frame?after=N` (long-poll JPEG), `/photo`, `/cmd?c=start|stop|front|back|q2160|q1080|q720|q480`.
- Quality: the owner wants the highest by default (4K, 10 fps) and lowers it himself on the laptop page. No flash button, no sound.
  Photos come from the video frame (no shutter sound on the phone).
- The phone screen goes black (brightness 0) while the camera runs; tap shows controls. iOS stops the camera in the background and always shows the green camera dot.
- Recording and photos are made in the laptop's Chrome (MediaRecorder on a canvas) and saved there only; nothing is stored on the phone.
- `-shot idle|overlay|denied` and `-demo` (drawn frames, server running) are used by the workflow's ZaCam test step.
- Zajobb (the owner's laptop program, not in this repo) has a "الكاميرا" button that scans port 8081 and opens the page.

## Picsart API
- Local photos are first uploaded to `https://upload.picsart.com/v2/files` (multipart: `file`, `type=editing-temp`,
  `Authorization: Bearer <key>`); the returned URL goes into `imageUrls`. Data URIs are rejected by the API.
- Models run through `POST https://api.picsart.com/workflows/v1/models/submit`, then poll `/{id}/result`.
- Body shape: `{"params": {"model": "<id>", "params": {...}}}`. Cost comes back in `response.usage.credits` (USD).
- Verified working: `picsart-sod-v8-2` (remove background). Others are wired from the official SDK types but not all were tested.
- The API key is typed by the owner in Settings and kept in the Keychain. Never hard-code, log or commit a key.

## Design
- Light, white, roomy; a single accent colour; tiles `#F4F4F6`; corners 20. Dark mode must keep working (Settings ← المظهر).
- The editor is always dark around the photo.
- Home cards open the editor through a start code (`panel:`, `ai:`, `frame:`, `filter:`, `effect:`, `backdrop:`, `bgop:`),
  see `EditorView.loadImage`. Other codes (`camera`, `collage`, `catalog:<section>`, `canvas:<backdrop>[:WxH]`) are handled in `AppState.launch`.
- Filters and effects replace each other (`applyLook` in the editor keeps the photo as it was before any filter); they must never stack.
- Ready backgrounds (`Backdrop` in `Filters.swift`), effects (`FX.effects`) and the collage maker (`FX.collage`) run on the phone, free.

## Rules
- Keep Arabic text and RTL layout. Month names: يناير … ديسمبر.
- Do not remove existing features unless the owner asks.
- AI tools must show their price before the owner taps them.
- The app is for the owner's own phone only; do not add accounts, analytics, ads or subscriptions.
