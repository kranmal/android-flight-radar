# How it works

This page describes the Android app first. The iPhone app is [further down](#iphone-app).

The screens are a web page inside the app. Java fetches the data, runs the alerts and talks to the phone. This lets the screens be tested in a desktop browser. There are no Android libraries to download.

```
adsb.fi, adsb.lol, or your receiver
        |
     Engine.java  ->  Core.java (positions, alerts)
        |                |
        |                +-> notifications, speech, logbook, widget
        v
   MainActivity.java  <->  assets/app.js (screens)
```

| File | Purpose |
|---|---|
| `Core.java` | Distances, closest approach, reading feeds, alert rules, rain colours. No Android code, so it can be tested anywhere |
| `Engine.java` | Fetching, settings, notifications |
| `MainActivity.java` | Web view, location, permissions, desk mode |
| `WatchService.java` | Watching while the app is closed |
| `Rain.java` | Joins and recolours rain radar tiles |
| `Compass.java`, `Voice.java` | Direction and tilt, spoken alerts |
| `Logbook.java` | SQLite logbook |
| `Reminder.java`, `Widget.java` | Space Station reminders, home screen widget |
| `Names.java` | Aircraft and airline names |
| `Compat.java` | Newer Android calls reached by name, so the app builds with Ubuntu's older platform library |
| `assets/app.js`, `index.html` | Screens |
| `assets/iss.js` | Space Station passes |
| `assets/places.js`, `airlines.txt` | Towns, airports and airlines |

The Java files are in `app/src/main/java/uk/ketan/radar`.

## Data services

| Service | How often |
|---|---|
| adsb.fi | Every 5, 10 or 30 seconds while open, every minute while watching |
| adsb.lol positions | Only if adsb.fi fails, at most every 3 minutes. Without a key it allows 500 requests a day |
| adsb.lol routes | Once per callsign |
| RainViewer | About every 4 minutes while rain is on |
| CelesTrak | At most every 12 hours |

Please keep to these limits if you change the code. "Too many requests" replies are respected, and credits are shown in Settings.

## Rain

Tiles come from RainViewer at zoom 7, the most detailed it offers for free. They are joined into a square reaching 50 nautical miles each way. The colours are changed to purple and pink so that rain can't be mistaken for a plane's height colour: light from 15 dBZ, steady from 30 and heavy from 40.

## Space Station

`iss.js` uses the SGP4 model from satellite.js. A pass is listed when the station is above 10°, in sunlight, and the sun is at least 6° below your horizon, for a minute or more. Checked against [Skyfield](https://rhodesmill.org/skyfield/) over 84 passes from two cities, rise and set times agreed to within half a second. In practice, the age of the orbit data matters more.

## Building

`build.sh` runs the checks in `CoreCheck.java`, then builds and signs the APK with Ubuntu's own packages.

The first build makes a signing key, `flightradar.jks`, which Git ignores. **Keep a copy.** Android only installs an update over the old version if both have the same key. To use your own password, set `RADAR_KEY_PASSWORD` before every build:

```
export RADAR_KEY_PASSWORD='something long'
./build.sh
```

Android Studio uses the same key if it is there, otherwise its own debug key.

## iPhone app

`ios` holds a separate app written in Swift and SwiftUI. It follows the same rules and limits as the Android one, and reads the same fonts, place list, airline list and `iss.js` from `app/src/main/assets`.

| Folder | Purpose |
|---|---|
| `Shared` | Calculations, feeds, names and settings, used by the app and the widget |
| `FlightRadar` | Screens, rain, alerts, logbook, compass, Space Station |
| `FlightRadarWidgets` | Home Screen widget |
| `FlightRadarTests` | Checks for the calculations. Run them in Xcode with Product > Test |

## Before publishing on Google Play

- `USE_EXACT_ALARM`, used for Space Station reminders, is meant for clock and calendar apps. Replace it.
- adsb.fi and RainViewer are for personal use. Ask them first.
- Google Play asks for a newer target version than 34.
