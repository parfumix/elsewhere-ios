# Elsewhere

An ambient sound app for iPhone. Sounds sit around you on a painted landscape: drag one closer to make it louder, move it left and it comes from the left.

## Run it

1. Open `Elsewhere.xcodeproj` in Xcode 16 or later (iOS 17 is the minimum).
2. Select the Elsewhere target, then Signing & Capabilities, and pick your team. Change the bundle ID (`dev.openbyte.elsewhere`) if you like.
3. Choose your iPhone and press Run.

No Mac? Push this folder to GitHub. `.github/workflows/build.yml` compiles it on a macOS runner.

**Status:** this code was written without a Mac. It was parsed and type-checked against stand-ins for Apple's frameworks, and the looping logic was run and tested, but it has not yet been compiled in Xcode or heard on a device. Expect to fix a few small things on the first build.

## How it works

| File | Job |
| --- | --- |
| `Audio/LoopWeaver.swift` | Overlaps random passages of each recording so nothing audibly loops |
| `Audio/Voices.swift` | Continuous sounds streamed from disk, and one-off events such as thunder |
| `Audio/AudioStage.swift` | 3D mixing, reverb, limiter, interruptions and output changes |
| `Audio/HeadTracker.swift` | AirPods head tracking |
| `Model/Field.swift` | App state, the shared gust of wind, the sleep timer, lock-screen controls |
| `Model/Night.swift` | Sleep mode's schedule: fall asleep, quiet, then a gentle morning |
| `Model/WakeAlarm.swift` | The backup alarm, using AlarmKit (iOS 26) |
| `Resources/*.xcstrings` | Romanian: screens (`Localizable`), sounds and places (`Library`), permissions (`InfoPlist`) |
| `Model/Session.swift` | Focus rounds with breaks, and zen breathing |
| `Model/PlaceMaker.swift` | Sends a description to the server and checks the place that comes back |
| `Views/SessionView.swift` | The focus ring and the breathing circle |
| `Views/NightView.swift` | The dark bedside clock |
| `Views/SceneView.swift` | The landscape, drawn from what is playing |
| `Resources/catalog.json` | Every sound and place. Edit this to add your own |

To add a sound, put an MP3 (44.1 kHz) in `Resources/Sounds` and add an entry to `catalog.json`.

## Describe a place

`server/` is a small Node program that asks DeepSeek to turn a description into a place, using only the sounds in `catalog.json`. The API key lives there, never in the app. The app finds it through `PlaceServer` in `Config/Info.plist` and shows who it is with the token in `Elsewhere/Resources/PlaceToken.txt`. That file is not in git; without it, the app hides the feature.

```bash
cd server && npm install
npm test
npm run build   # one file, dist/server.mjs
```

It runs under pm2 behind nginx, with the files in `server/deploy`. Its `.env` holds `DEEPSEEK_API_KEY`, `APP_TOKEN` (the same token as in the app), and optionally `PLACES_PER_DAY` (200), which caps what it can cost. Build and deploy it again after adding sounds.

## Before you sell it: sound licences

The recordings come from [Moodist](https://github.com/remvze/moodist), which says its sounds are under either the Pixabay Content License or CC0, without saying which is which. I trimmed them and evened out their volume. Before releasing on the App Store, trace each file to its source or replace it with one whose licence you have on record. Brown noise was generated and is free to use. The church bell is [Campane Dardine – Angelus Mezzogiorno](https://commons.wikimedia.org/wiki/File:Campane_Dardine_-_Angelus_Mezzogiorno.wav) from Wikimedia Commons, under CC0.
