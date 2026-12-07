# bonflow-app

[![CI](https://github.com/bonflow/bonflow-app/actions/workflows/ci.yml/badge.svg)](https://github.com/bonflow/bonflow-app/actions/workflows/ci.yml)
[![Release](https://github.com/bonflow/bonflow-app/actions/workflows/release.yml/badge.svg)](https://github.com/bonflow/bonflow-app/actions/workflows/release.yml)
[![Latest release](https://img.shields.io/github/v/release/bonflow/bonflow-app?display_name=tag&sort=semver)](https://github.com/bonflow/bonflow-app/releases/latest)
[![Contract](https://github.com/bonflow/bonflow-app/actions/workflows/contract.yml/badge.svg)](https://github.com/bonflow/bonflow-app/actions/workflows/contract.yml)
![Flutter](https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=white)
![Platforms](https://img.shields.io/badge/platform-Android%20%7C%20Web-informational)
[![Website](https://img.shields.io/badge/web-bonflow.ch-blue)](https://bonflow.ch)

**[BonFlow](https://bonflow.ch)**: self-hosted ordering system for restaurants and venues. More at
[bonflow.ch](https://bonflow.ch).

Flutter app for servers on the floor: log in, pick a table, take an order and submit it to
[bonflow-server](https://github.com/bonflow/bonflow-server), which routes it to the stations
(printers and displays). Payment is not part of this app.

The overall design is in the server repo:
[docs/architecture.md](https://github.com/bonflow/bonflow-server/blob/main/docs/architecture.md).

## Structure

Feature-first, state with Riverpod, navigation with go_router.

```
lib/
├── main.dart, app.dart, router.dart   (router redirects by session state)
├── core/           config (optional --dart-define preset), Dio clients, token + local storage, ApiError
├── features/
│   ├── auth/       login repository, session controller (token refresh)
│   ├── login/      waiter list + PIN dialog
│   ├── masterdata/ master data models, ETag cache, controller
│   ├── tables/     table overview per area
│   ├── order/      table detail, open orders, station status, follow-up, storno, complete
│   └── menu/       categories, articles, modifier sheet
└── l10n/           ARB files (de, en), generated code in lib/l10n/generated
```

New orders are queued on the device while the server is unreachable and sent automatically (follow-up orders and storno need the server). Not yet included: generated API client.

## First-time setup

The platform folders (`android/`, `ios/`, ...) are checked in. Requires Flutter 3.50 / Dart 3.14 or
newer.

```bash
flutter pub get      # also generates the localizations
flutter analyze && flutter test
flutter run
```

The server address is entered in the app on the login screen (and can be changed there via the
server icon). It is stored on the device. For development it can be preset with
`--dart-define=API_BASE_URL=https://your-domain`.

Local dev server over plain HTTP works in debug builds on Android. In the Android emulator
`localhost` is the emulator itself: use `http://10.0.2.2:8080` for the server on your computer
(on a real phone use the computer's LAN IP).

The Android manifest declares the `INTERNET` permission for release builds. The app expects the
server over HTTPS; plain HTTP is blocked by Android and iOS unless you add a cleartext exception.

### Material / Cupertino

Since Flutter 3.50 Material and Cupertino are no longer part of the SDK. The app imports
`package:material_ui/material_ui.dart` and `package:cupertino_ui/cupertino_ui.dart` (already
migrated; `flutter pub upgrade --major-versions` pins their versions). See the
[migration guide](https://docs.flutter.dev/release/breaking-changes/material-ui-and-cupertino-ui).

## API contract

The server's OpenAPI spec is the contract. The app talks to the API through hand-written
repositories; `test/contract` checks them against a snapshot of the spec
(`test/contract/openapi.json`): every request must match an operation and its request schema, and
responses generated from the spec (all properties filled) must be parsed by the app's models.

```bash
tool/update_contract.sh [tag]    # fetch the spec of a bonflow-server release (default: latest)
flutter test test/contract
```

The `contract` workflow runs this weekly against the latest server release. To use a generated
client instead, see `tool/generate_api.sh` (not used at the moment).

## Run

```bash
flutter run   # enter the server address on the login screen
```

## Release

A `v*` tag builds a signed Android APK and the web build and attaches both to a GitHub release
(`bonflow-app-vX.Y.Z.apk`, `bonflow-app-web-vX.Y.Z.zip`) and pushes the web build as the image
`ghcr.io/bonflow/bonflow-app-web:X.Y.Z` (and `latest`):

```bash
git tag v0.1.0 && git push origin v0.1.0
```

The version name comes from the tag, the Android build number from the workflow run number, so
`pubspec.yaml` needs no bump.

**One-time setup: Android signing key.** Keep the key forever: an app can only be updated by an
APK signed with the same key.

```bash
keytool -genkey -v -keystore bonflow.jks -keyalg RSA -keysize 2048 -validity 10000 -alias bonflow
base64 -w0 bonflow.jks   # macOS: base64 -i bonflow.jks
```

Add four repository secrets (Settings → Secrets and variables → Actions): `ANDROID_KEYSTORE_BASE64`
(the base64 output), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` (`bonflow`) and
`ANDROID_KEY_PASSWORD`. For a local signed build create `android/key.properties` with
`storeFile`, `storePassword`, `keyAlias` and `keyPassword` (the file is git-ignored).

**Web:** the build is made for the path `/app/` and without a service worker
(`--pwa-strategy=none`), so browsers load the current version after an update instead of
keeping an old copy. The image above can be used in two ways:

- **Serve (default):** the container serves the app itself with Caddy on port 80 under `/app/`
  and keeps running, so it updates like any other container (`docker compose pull && docker
  compose up -d`):

  ```yaml
  web:
    image: ghcr.io/bonflow/bonflow-app-web:latest
    restart: unless-stopped
    ports:
      - "9091:80"   # open http://<host>:9091/app/
  ```

  The app then runs on a different origin than the API, so set `BONFLOW_API_ALLOWED_ORIGINS`
  on the server (e.g. `http://<host>:9091`).
- **Copy:** if a volume is mounted at `/target`, the container copies the files into it and
  exits. This is what the server's docker compose does with `COMPOSE_PROFILES=web` in `.env`
  (the files land in the proxy's volume; see `docs/setup-caddy.md` in `bonflow-server`). Open
  `https://<your-domain>/app/`; app and API then share one origin and the web app uses it as the
  server address on its own (no input at the login).

On any other static web server it has to be served under `/app/`; if it runs on another origin,
set `BONFLOW_API_ALLOWED_ORIGINS` on the server.

## Status

Working: PIN login with token refresh, master data with ETag cache, table overview, order taking
(new order, follow-up, storno, completion) with station status, offline queue for new orders,
German/English strings.
