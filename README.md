# Android Flight Radar

A live flight radar for Android phones. It shows the planes around you on a round, sweeping scope, with their airline, route, type and height, and tells you when something interesting flies over.

There is no account, API key or server. It is the phone version of [ESP32 Flight Radar](https://github.com/kranmal/esp32-flight-radar).

| Radar | Rain overlay | Nearby planes | Plane details |
|:---:|:---:|:---:|:---:|
| ![Round radar with planes, towns and airports](docs/radar.png) | ![Radar with rain drawn over it](docs/rain.png) | ![List of planes, nearest first](docs/nearby.png) | ![Route, direction to look and altitude chart](docs/details.png) |

| Point at the sky | Logbook | Alerts | Space Station |
|:---:|:---:|:---:|:---:|
| ![Sky view naming the plane being pointed at](docs/sky.png) | ![Daily totals and rarest catch](docs/logbook.png) | ![Alert switches](docs/alerts.png) | ![Next visible pass with its path](docs/space-station.png) |

![Desk mode: the radar beside large text about the nearest plane](docs/desk.png)

*Simulated flights, rain, logbook and passes over London, taken from the app's screens in a desktop browser.*

## Features

- **Radar** at 10, 25 or 50 nautical miles, with towns and airports. It can turn to match the way you face
- **Rain overlay** with the last two hours to play back
- **Plane details:** airline, route, type, height, speed, and where to look
- **Point at the sky** to find out which plane you are looking at
- **Alerts** for low flyovers, aircraft types, airlines, single flights, military aircraft and emergency codes, with quiet hours and spoken alerts
- **Logbook** of every plane that comes close, kept on the phone
- **Space Station passes** you can actually see, with reminders
- **Home screen widget** and a landscape **desk mode**
- Works with your own ADS-B receiver
- Nautical, imperial or metric units

Planes are coloured by height: orange below 5,000 ft, yellow below 20,000 ft and blue above that.

## Install

You need Android 8.0 or newer. There is no ready-made download yet, so build it first. Either:

**Android Studio:** clone the repository, open the folder and press Run.

**Ubuntu, without Android Studio:**

```
git clone https://github.com/kranmal/android-flight-radar.git
cd android-flight-radar
sudo apt install aapt apksigner zipalign dalvik-exchange libandroid-23-java android-sdk-platform-23 \
  android-framework-res libandroid-json-java openjdk-8-jdk-headless
./build.sh
```

This makes `FlightRadar.apk`. Copy it to your phone and open it. Building is explained further in [How it works](docs/how-it-works.md#building).

## Use it

See the [user guide](docs/user-guide.md).

## Status

This is an early version. The calculations have automatic checks and the screens have been tested in a desktop browser. The `build.sh` route is the one used so far; the Android Studio build has not been tested. Location, compass, widget, speech and background alerts depend on the phone and need more testing on real devices.

## Limits

- Only aircraft picked up by volunteers' receivers appear. Some military and private aircraft don't.
- Routes are looked up by callsign and are sometimes missing or wrong.
- Rain is past radar, not a forecast.
- Phone compasses are often a few degrees out.
- **Not for navigation.**

## Privacy

- Your location, rounded to about 1 km, is sent to adsb.fi, or to adsb.lol when adsb.fi is unavailable.
- Callsigns of nearby planes are sent to adsb.lol to look up routes.
- RainViewer sees which map squares are requested, each about 100 nautical miles across in the UK.
- The phone's own place search is used to name your location and to find places you type.
- The logbook and settings stay on the phone. There are no adverts or analytics.

## Credits

- Planes: [adsb.fi](https://adsb.fi), for personal, non-commercial use, at up to one request a second
- Backup and routes: [adsb.lol](https://www.adsb.lol), ODbL
- Rain: [RainViewer](https://www.rainviewer.com), for personal use
- Space Station orbit: [CelesTrak](https://celestrak.org), with [Where the ISS at?](https://wheretheiss.at) as backup

## Licence

The code is under the [MIT licence](LICENSE). The bundled font, orbit library and place and airline lists have their own licences, listed in [THIRD_PARTY.md](THIRD_PARTY.md). The data services have their own terms, so check them before any commercial use.
