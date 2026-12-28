# User guide

This describes the Android app. The iPhone app works the same way, apart from the [differences listed in the README](../README.md#iphone).

## First start

Allow location so the radar can centre on you. If you say no, it starts over London; choose your own place in **Settings > Radar centre**. Planes usually appear within a few seconds.

## Radar

| Do this | To |
|---|---|
| Tap a plane | Show it on the card below. Tap the card for full details |
| Tap **10**, **25** or **50** | Change the range |
| Tap **Low**, **Mid** or **High** | Hide or show planes at those heights |
| Top left button | Point the phone at the sky |
| Top right button | Turn rain on or off |
| Bottom left button | Turn the radar to match the way you face. Hold the phone flat |
| Bottom right button | Show only one airline, type or place |

Labels shorten or disappear where planes are close together. Tap the plane to see everything.

**Next overhead** is the next plane expected within 2 nautical miles of you in the next 15 minutes. It assumes the plane keeps going straight.

## Rain

The line under the radar gives the time of the picture, or says that there is no rain or no connection. Press play, or drag the slider, to go back up to two hours. Planes fade while you look back, because they are always shown where they are now.

## Point at the sky

Hold the phone up as if taking a photo. The app names the plane you are pointing at, or tells you which way to turn for the nearest one. If it says the compass is unsure, wave the phone in a figure of eight, away from metal.

## Alerts

Switch the ready-made alerts on or off, or tap **New alert** for a type, flight, airline or low flyover. The same plane stays quiet for 30 minutes after an alert.

| Setting | What it does |
|---|---|
| Keep watching when closed | Checks once a minute with the app closed. Android shows a notification while it runs. Uses more battery |
| Space Station passes | Reminds you 10 minutes before each pass you can see |
| Speak alerts | Reads alerts aloud |
| Quiet hours | Nothing buzzes or speaks, **including emergency alerts**. Alerts are still listed |

If alerts stop when the app is closed, your phone may be closing it to save battery. Look for the battery setting for Flight Radar and choose unrestricted.

## Logbook

Records each plane that comes within 5 nautical miles. It only records while the app is open, or while **Keep watching when closed** is on. The same plane returning within an hour counts as one sighting.

## Space Station

Lists passes in the next 10 days when the sky is dark and the station is in sunlight. **Show me where** guides you to the spot it will appear. Look for a bright, steady light moving smoothly. Clouds aren't taken into account.

Open the app about once a week so the orbit and reminders stay up to date.

## Widget and home screen icon

Add either from **Settings**. The widget refreshes about every 30 minutes, or when you tap its refresh button.

## Your own receiver

In **Settings > Live data from**, choose **My receiver** and type its address, such as `192.168.1.50`. The app looks for `aircraft.json` in the places used by tar1090, readsb, dump1090 and SkyAware. You can also type the full address of the file.
