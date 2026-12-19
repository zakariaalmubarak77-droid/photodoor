# PhotoDoor — notes for coding agents

PhotoDoor is the owner's private iPhone app (SwiftUI, iOS 16+). The whole UI is Arabic and right-to-left.
The owner is not a programmer: explain what you changed in short, simple Arabic lines.

## Build (there is no Mac)
- Every push to `main` runs `.github/workflows/build.yml` on a macOS runner.
- XcodeGen generates the Xcode project from `project.yml`; do not commit an `.xcodeproj`.
- `xcodebuild` makes an UNSIGNED build. Never add code signing, teams or provisioning.
- The result is published to the `dist` branch as `PhotoDoor.ipa`. The owner installs it through an IPA-signing store.
- The same workflow launches the app on an iOS simulator with `-shot <screen>` and saves screenshots to `dist/shots/`.
  Use them to check your work. Photo-library screens cannot be captured there (system permission dialog).
- After every push, check that the workflow passed before telling the owner a version is ready.
- Bump `CFBundleShortVersionString` / `CFBundleVersion` in `project.yml` for each version given to the owner.

## What is where
- `Sources/App.swift` — app entry, tab bar, navigation state (`AppState`), screenshot hook (`Shot`).
- `Sources/Theme.swift` — colours and shared UI pieces.
- `Sources/Home.swift` — home screen, settings, text-to-image screen, tool catalogue (`AITool`, `LocalTool`).
- `Sources/Library.swift` — photo library, albums, month sections, photo picker.
- `Sources/EditorScreen.swift` — the editor (AI, adjust, filters, crop, background, text, draw, frame).
- `Sources/Filters.swift` — on-device image tools (Core Image, Vision).
- `Sources/AI.swift` — Picsart API Platform client and model list with prices.
- `Sources/Works.swift` — history of produced images and the spending counter.
- `Sources/Server.swift`, `Web.swift`, `KeepAlive.swift` — a small HTTP server on port 8080 that lets the owner's
  own laptop browse the phone's photos over home Wi-Fi (PIN 665858). It must keep working and has no screen in the app.

## Picsart API
- Local photos are first uploaded to `https://upload.picsart.com/v2/files` (multipart: `file`, `type=editing-temp`,
  `Authorization: Bearer <key>`); the returned URL goes into `imageUrls`. Data URIs are rejected by the API.
- Models run through `POST https://api.picsart.com/workflows/v1/models/submit`, then poll `/{id}/result`.
- Body shape: `{"params": {"model": "<id>", "params": {...}}}`. Cost comes back in `response.usage.credits` (USD).
- Verified working: `picsart-sod-v8-2` (remove background). Others are wired from the official SDK types but not all were tested.
- The API key is typed by the owner in Settings and kept in the Keychain. Never hard-code, log or commit a key.

## Rules
- Keep Arabic text and RTL layout. Month names: يناير … ديسمبر.
- Do not remove existing features unless the owner asks.
- AI tools must show their price before the owner taps them.
- The app is for the owner's own phone only; do not add accounts, analytics, ads or subscriptions.
