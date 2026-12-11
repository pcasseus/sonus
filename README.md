# Sonus

**Your music. Your library. Your story.**

Sonus is a personal, local-first music player for Android, built with Flutter.

It brings together local music playback, a customizable music library, personal listening charts and listening-history insights in one experience.

Sonus does not treat your music as a collection of files. It turns it into a personal music experience built around the artists, albums and songs you actually listen to.

## Features

### Your music library

- Import music from folders on your device.
- Browse your artists in the Artist Roster.
- Explore artist and album profiles with artwork and release editions (for example, standard and deluxe).
- Manage metadata, blacklist songs and look after songs that are no longer available.

### Music playback

- Play your local music with queue management and shuffle.
- Use the mini-player and the full-screen player.
- Control playback from Android's media notification and lock screen.
- Build and play your own playlists, each shown as a record sleeve with an album-art collage you can design.
- Living Playlists fill themselves from rules (streams, chart peaks, recency and more), each song with the reason it is there; Made by Sonus collections such as Former Number Ones, Forgotten Favorites and Deep Cuts update as you listen.

### Sonus Hot 100

- Personal music charts built from your own listening, for songs and for albums and EPs.
- Weekly and all-time standings, chart movement, peaks and chart history.
- Chart Forecasting: Monday Early, Wednesday Midweek and Saturday Final projections of the week's Top 100 and album chart, published once each and kept apart from the official chart.
- The Records Ledger: artist, song and album records reconstructed from finalized weeks, with ties, reigns and a record watch.

### Sonus Moments

- Follow your chart history as music-news-style stories: debuts, new peaks, number ones, milestones, comebacks and chart exits.
- Open any story for the full account, with its chart journey and related releases.
- Sonus Base (@sonusbase) reports records, chart battles, career comparisons and your listening trends; every prediction is labelled as a projection.

### Discovery

- Rediscover music already in your library: forgotten tracks, songs back in rotation, deep cuts and albums you have barely played, each with the reason it was suggested. Worked out on your device.

### Listening insights

- See your listening at a glance on Home.
- Explore detailed statistics in Insights and in each song's stats: top artists and songs, listening time and how your favourites change over time.

### Personalization

- Choose from nine visual themes, with artwork-led screens.
- Accessibility options include larger text, high contrast, reduced motion and lower visual effects.

### Optional account and cloud sync

- Sonus works fully offline, with your music staying on your device.
- You can sign in with Google to back your library up to the cloud and sync it.

## Built with

Flutter · Dart · SQLite · Android

## Getting started

```
flutter pub get
flutter run --flavor prod
```

The app has two Android flavors: `prod` is Sonus itself (`com.sonus.sonus_next`), and `qa` is a separate "Sonus QA" install (`com.sonus.sonus_next.qa`) with its own data and no cloud, for testing on a phone beside the real app. Release builds use `tool/build-release.ps1`; QA builds use `tool/build-qa.ps1`.

Every build gets a new versionCode: the whole minutes since 2026-01-01 UTC. Both build scripts reserve it in a build ledger shared by all worktrees on the PC (`%LOCALAPPDATA%\Sonus\build-ledger.csv`, or `-Ledger`), which refuses a code that is not above every earlier one. They also refuse an APK whose package, artwork provider or signing certificate is not the expected one. `tool/build-release.ps1 -Mode debug` builds the debuggable app that phone backups need.

`tool/install-device.ps1 -Serial <serial or ip:port> -BackupRoot <folder> -Apk <apk>` updates the app on a device over USB or Wireless debugging. It only installs a recorded build with a higher versionCode, signed like the installed app, and only after a verified backup. It never uninstalls, clears data or downgrades, and it checks the installed app and its data afterwards. Run it again with `-CheckOnly -Baseline <report.json>` after opening the updated app, to confirm no data was lost. It needs Python for its database check (`tool/sonus_db_check.py`).

Sonus runs fully without an account. Sign-in and cloud sync are turned off unless the build is given its own account configuration. An example file for that configuration is in `config/`.

## Project status

Sonus is an actively developed personal Android music application. It continues to evolve, with improvements to playback, music library management, listening insights and personalized music experiences.
