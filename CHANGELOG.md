# Changelog
## v2.0.0 (unreleased)

- Aura works without an AEMET key. Forecast, warnings, text forecasts, station readings, radar, satellite and surface charts come from AEMET's public website, and the key is now an optional backup. The key page is gone from the first launch.
- Warnings are matched to your town's own warning zone instead of the whole province, and tapping the warning sign, in the app or in a widget, takes you to its message.
- The community text forecast comes first and the national one below it.
- A new satellite card with infrared, visible and air mass pictures.
- Tap the radar, satellite or surface chart to open it full screen, pinch and pan, and play the last hours or the coming days. The radar view offers all 17 radars.
- Coastal towns get a beach card (sky, wind, waves, water temperature and UV for today and the next two days) and the coast's marine bulletin.
- A new mountain screen with AEMET's forecast for each mountain area and its avalanche bulletins, as published.
- A new screen with the singular weather reports of the last year (tornadoes, downbursts, large hail and more) from AEMET's Sinobas, on a map.
- A switch in Ajustes to turn news off. With it off, Aura does not contact the news sites at all.
- A warning that has not started yet says which day it starts, with an outlined sign. The one in force comes first, the card mentions a worse one coming later, and notifications say when it begins.
- The notice about an expiring or rejected key moved from under the weather to Ajustes.
- The last saved weather appears at once while Aura refreshes. With no connection and nothing saved, there is a button to try again.
- The bottom of the screen shows when AEMET issued the forecast, and a forecast file older than 36 hours is no longer accepted.
- Refreshing several places is quicker, and a widget gives up after 20 seconds and shows what it has.
- Your key no longer follows a redirect away from AEMET's API, and news links are limited to web addresses.

## v1.5.0 (build 1)

- Aura no longer stops updating without saying why when AEMET expires or rejects your key. A notice under the weather appears a week before the key lapses, once it has, or whenever AEMET rejects it, and Ajustes shows the expiry date, links to the renewal page and has a Paste button for the new key.
- Keys that AEMET only accepts as a URL parameter work again. Aura tries the header first and remembers which form each key needs, so there is no extra request on every refresh.
- The moon is drawn where it really is in the sky, with its true phase and tilt, and is left out while it is below the horizon. Once it has set, the Luna strip draws its whole path, shows when it set and counts down to the next sunrise.
- The medium widget keeps the next four hours at a fixed width, and a long condition like "Cubierto con lluvia escasa" wraps on the left instead of squeezing them.
- Failed refreshes and backoff are now logged, so a stall can be diagnosed from the device.

## v1.4.0 (build 1)

- Location search puts the exact city first, so searching Zaragoza finds Zaragoza instead of the whole province. Typing "name, province" narrows towns that share a name.
- Widgets and the Watch stay current more reliably: refreshes no longer collide, the app finishes its refresh before suspending, and the phone and Watch share one rate-limit back-off.
- The Watch and its complications use the phone's place when their own has no current data, and duplicate pushes to the Watch are skipped.
- A notice appears when a refresh fails and older data is still on screen.
- Fixed the XL widget sun arc, the Watch sun overlap, a hidden moon and a wrapped Predicción title. Verified support for the iOS, iPadOS and watchOS 27 SDKs.

## v1.3.0 (build 1)

- Added a tap-to-refresh button on the Apple Watch app, since the swipe/Digital Crown gesture doesn't reliably trigger a refresh on real hardware.
- The Watch now shows its last-updated time and whether an AEMET key is saved, and re-syncs its snapshot the moment it requests a missing key from the phone.
- Confirmed the Watch's background auto-refresh fires and reschedules reliably on real hardware, so the complication stays current even with the wrist never raised.
- The national forecast sheet's Hoy/Mañana/Pasado mañana segments each show a clear day header now, instead of running together as one paragraph.
- Built and verified clean against the iOS/iPadOS/watchOS 27 SDKs (Xcode 27): adopted Swift 6 language mode across every target, fixed the concurrency and deprecation warnings that came with it, and added privacy manifests declaring the file-timestamp and UserDefaults usage the app already had.

## v1.2.0 (build 8)

- Two new cards on iPhone and iPad, drawn from AEMET's national products: a surface analysis map with isobars, pressure centres and fronts (pinch to zoom, with a legend), and the national text forecast written by AEMET's forecasters, with today on the card and the next four days a tap away.
- The whole interface now follows your device language. On a non-Spanish device the app, the widget setup and the Watch read in English, while the forecast itself keeps AEMET's own Spanish wording.
- Current conditions are worked out the moment you look, so a reading cached yesterday no longer shows yesterday's weather. The fix now covers the Lock Screen and the Watch complications too, and the big current temperature is always the forecast for the current hour, never the day's high by mistake.
- The nearest-station card only appears when its reading is genuinely recent, judged by the station's own timestamp and AEMET's publish marker rather than a fixed timer, and its metric tiles now share one height.
- Widgets show a small staleness marker when their cached data is old, refresh their own location when it goes stale, and recover a location that had been stuck with no reading.
- A new help page explains how fresh each reading is and when it refreshes.
- Steadier refreshing: gentler pull-to-refresh throttling, clearer wording when AEMET's rate limit is hit, and observed-temperature rounding pinned to the same result across iPhone and Android.

## v1.1.1 (build 7)

- Fixed the current conditions on the Hoy screen sometimes showing the day's high instead of the real current temperature, with a sky description that could lag a day behind. The current hour now reads correctly, and a good reading is kept when a refresh comes back empty.
- Station and air-quality values now render at one consistent size, so a longer number no longer looks smaller than the one next to it.
- The Watch wind complication now colours the speed number by wind strength, on the same Beaufort scale as the vane beside it.
- The About screen now names the open-data sources (AEMET, MITECO, Copernicus) with links, and states plainly that Aura is an independent app that does not represent any government entity.

## v1.1.0 (build 6)

- Dynamic Type: the app's text now scales with the system Larger Text setting, keeping the tuned look.
- Tapping a widget now opens the exact location it shows.
- Apple Watch: full complication coverage across every accessory family (circular, corner, rectangular and inline) for UV, rain, wind, sun, air quality and avisos, plus daily máximas and mínimas.
- A station card with the real observed values from the nearest AEMET station.
- Smaller download: the bundled background art is about 58% lighter.
- Security: the AEMET key no longer persists to the disk cache, and the Keychain item is pinned to this device.
- Available in more countries, with an English-optimised App Store listing.

## v1.0.0

First release of Aura: Spain's weather, from official AEMET open data.

- Per-municipality forecast: sky, temperature, wind, UV index (with the day's sun-protection window), chance of rain and humidity.
- A narrated daily forecast, drawn from AEMET's official text.
- Hour-by-hour detail and a full seven-day outlook.
- A 24-hour or 12-hour time format, chosen once and applied everywhere: the app, the widgets and the watch.
- Air quality by pollutant, from the official network (MITECO / ICA).
- Sun and moon: sunrise and sunset with first and last light, solar noon and day length, and moonrise and moonset.
- Official weather warnings (avisos) when they matter, and a calm all-clear when there are none.
- A living background that follows the sun across the day, from dawn to dusk.
- An Apple Watch app with the same cards as on iPhone, plus a full complication catalog
  (temperature, wind, UV, rain, humidity, sun, hours, days and avisos) across the circular,
  corner, rectangular and inline slots. The aviso complication shows a calm struck-out marker
  when there is no active warning, instead of an "open Aura" placeholder.
- Home Screen and Lock Screen widgets, configurable by location and a Nature / City scene.
- A brief first-run intro that explains the free AEMET key and where the widgets live, with a skip.
- Runs on iPhone, iPad and Mac.
