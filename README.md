# Streamkier (Flutter Android & Cross-Platform)

A modern, ad-free streaming client for **Movies, TV Series, Anime, Short Dramas, AI Dramas, and Ad-Free YouTube**, built with **Flutter**.

---

## ✨ Features

- 🎬 **Fast Multi-Source Streaming**: Stream movies and series with instant server switching (**VidLink Pro**, **AutoEmbed**, **2Embed**, **VidSrc**).
- ▶️ **Ad-Free YouTube + Background Play**: YouTube itself with nothing around it, sign-in and preferences that last between launches, pre-roll/mid-roll JSON ad stripping, promoted slot hiding, background/lock-screen audio playback (`ForegroundService` + `WakeLock`), and automatic pause when switching tabs.
- 🤖 **AI Dramas**: Dramas made with generative AI, found live on YouTube and played in the YouTube tab.
- 📈 **Live Lists**: Trending, Asian dramas and recommendations come from live catalogs (Cinemeta, AniList) and refresh by themselves.
- ⛩️ **Anime Support**: Anime discovery via **AniList GraphQL** with custom stream scraping ported from `allmanga`.
- 🛡️ **Zero-Freeze Ad & Tracker Blocker**: Pre-compiled native regex content blockers + popup/redirect prevention and batched ad-block telemetry.
- 📡 **Stream Sniffer**: Intercepts and exposes direct `.m3u8` HLS playlist URLs with one-tap clipboard copy.
- 📺 **TV & Series Support**: Season selector, lazy-loaded episode guide with thumbnails, synopses, and immersive player controls that hide after 4 seconds or on tap.
- 🔊 **Remembers Everything**: Volume, server, position in each episode, last season, filters, tabs and window size.
- 🖥️ **Windows and Android Layouts**: Side rail, hover states and shortcuts (`Ctrl+F`, `Ctrl+1`–`5`, `F5`, `F11`) on Windows; bottom bar and back-button navigation on Android.
- 🔄 **In-App Updates (Android)**: Finds new GitHub releases, shows what's new, then downloads the APK and opens Android's installer. History and settings are kept.
- 📚 **Library & Watch History**: Keep track of your watchlist and resume watched episodes from where you left off.
- 🔍 **Unified Search**: Search across movies, TV series, anime, and dramas with live results and no duplicates.
- 🎨 **Streamkier Dark Theme**: Sleek dark aesthetic (`#0A0A0A`) with crimson/coral accents and custom launcher icons.

---

## 🏗️ Architecture

```text
streamkier/
├── lib/
│   ├── models/
│   │   ├── media_item.dart        # Unified Movie, TV, Anime, Drama model
│   │   ├── episode.dart           # Episode details & thumbnails
│   │   └── streaming_source.dart  # VidLink Pro, AutoEmbed, 2Embed, VidSrc, AllManga
│   ├── services/
│   │   ├── tmdb_service.dart       # REST client for TMDB (movies/tv)
│   │   ├── anilist_service.dart    # GraphQL client for anime
│   │   ├── allmanga_service.dart   # Hex cipher decipher & stream resolver
│   │   ├── drama_service.dart      # Live drama, movie & series catalogs and id lookup
│   │   ├── youtube_service.dart    # Finds AI-generated dramas on YouTube
│   │   ├── search_merger.dart      # Merges and de-duplicates search results
│   │   ├── player_script.dart      # Autoplay, volume & resume inside the player page
│   │   ├── app_web_view.dart       # Browser profiles on Windows
│   │   ├── app_window.dart         # Full screen on Windows
│   │   ├── update_service.dart     # Finds, downloads & installs new GitHub releases on Android
│   │   ├── ad_blocker_service.dart # Pre-compiled ContentBlockers & YouTube ad-strip/bg-play JS
│   │   └── storage_service.dart    # SharedPreferences local persistence
│   ├── providers/
│   │   ├── media_provider.dart     # Trending, search, categories, AI/Short dramas state
│   │   ├── library_provider.dart   # Watchlist & continue watching history
│   │   └── settings_provider.dart  # API keys, server selection & batched ad-blocking stats
│   ├── ui/
│   │   ├── screens/
│   │   │   ├── main_screen.dart    # Side rail / bottom bar shell and shortcuts
│   │   │   ├── home_screen.dart    # Featured banner, category chips, media rows
│   │   │   ├── youtube_screen.dart # Ad-free YouTube with background play
│   │   │   ├── search_screen.dart  # Live search grid across Movies, TV, Anime & Dramas
│   │   │   ├── details_screen.dart # Backdrops, season selector, lazy episode list
│   │   │   ├── player_screen.dart  # Immersive InAppWebView player, controls hide on tap or after 4s
│   │   │   ├── library_screen.dart # Watchlist & watch history tabs
│   │   │   └── settings_screen.dart# Preferences, server default & TMDB key configuration
│   │   ├── app_navigation.dart     # Tab state & opening titles
│   │   ├── widgets/
│   │   │   ├── continue_card.dart  # Continue Watching tile with progress
│   │   │   ├── media_card.dart     # GPU-optimized poster card with rating and tags
│   │   │   ├── media_row.dart      # Horizontal scrolling carousel
│   │   │   └── update_dialog.dart  # "Update available" dialog with download progress
│   │   └── theme.dart              # Streamkier dark theme palette
│   └── main.dart                   # App entrypoint & MultiProvider setup
└── android/                        # Android native config + BackgroundMediaService foreground service
```

---

## 🚀 Running the App

### Prerequisites
- Flutter SDK (>= 3.19.0)
- Android SDK & Device or Emulator (Android 5.0+ / API 21+)

### Commands
```bash
# Install dependencies
flutter pub get

# Run on connected Android device/emulator
flutter run

# Build release APK
flutter build apk --release
```
The generated APK will be at `build/app/outputs/flutter-apk/app-release.apk`.

### Publishing an Android update
The app looks at the latest GitHub release and offers it when its tag is newer than the installed version.

1. Raise **both** parts of `version` in `pubspec.yaml`, for example `1.1.0+2` to `1.2.0+3`. Android refuses an update whose number after the `+` is lower.
2. Run `flutter build apk --release`.
3. Create a GitHub release tagged with the same version (`v1.2.0`) and attach the APK. The release text is shown in the update dialog. Drafts and pre-releases are ignored.

Every release must be signed with the same key, or Android refuses to install it over the old version. Releases use the debug key in `~/.android/debug.keystore` of the PC that built v1.0.0. Keep a private backup, never commit it, and check a build with `apksigner verify --print-certs app-release.apk`. The SHA-256 must be:
```
f812e454dec1b87fa2b16d3285bd89401693eb46cc3ef0a088168749f753d112
```

---

## 🔑 Configuration
By default, the app includes a fallback TMDB access key so it works out of the box. You can enter your own free TMDB API Key anytime in **Settings > TMDB API Key**.
