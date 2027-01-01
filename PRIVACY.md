# Aura Privacy Policy

_Last updated: 1 January 2027_

Aura is a personal weather app for Spain. This policy is short because Aura collects almost
nothing, and none of it reaches me.

- No account. No sign-up. No tracking. No analytics. No ads.
- No servers of mine. For the weather, Aura talks to Spain's official public data services
  and to public open-data sources. The news card also reads feeds from four publishers. It
  never phones home to me, because there is no “Aura cloud”.
- On iPhone, iPad and Android, your location is matched to your municipality entirely on
  your device. Only that municipality's public code and centre point (never your actual
  position) leave it. It is never linked to your identity, because Aura has no accounts. The
  Pebble faces work differently.
- It's open source, so you can check every word of this for yourself:
  [aura-apps](https://github.com/mabaeyens/aura-apps) (iPhone, iPad, Apple Watch) and
  [aura-android](https://github.com/mabaeyens/aura-android).

## What data Aura collects

None that comes to me. Aura has no backend of mine, no analytics SDK, and no advertising. I
don't receive, store, or sell any of your data. I couldn't if I wanted to.

## Your location

If you grant location access (“While Using the App”), Aura asks for a coarse,
kilometre-level location and, on your device, matches it to the nearest Spanish municipality
from a list bundled in the app, the same list you can pick from by hand. Only public
identifiers then leave your device: that municipality's official code (its INE code), and codes that follow from it (its warning area, its
region, its coast and beaches, the nearest weather station and weather radar), are sent to AEMET, the code of the nearest air-quality station to MITECO, and that municipality's
centroid coordinates to Open-Meteo for the hourly UV index, to fetch the forecast, the air
reading, and the UV. From these apps, your actual coordinates never leave your device, the
request carries no name, account, or device identifier that ties it to you, and Aura keeps
no history of where you've been.

You can decline location access and Aura still works; you just choose the place yourself.

## The services Aura talks to

- **AEMET**, the Spanish State Meteorological Agency (Agencia Estatal de Meteorología). On iPhone, iPad and Apple Watch, the weather comes from its public website, [www.aemet.es](https://www.aemet.es), with no key or account: forecasts, warnings, UV, written forecasts and station readings, and, on iPhone and iPad, radar, satellite images, surface charts and the beach, coast and mountain forecasts. The singular weather reports come from AEMET's sinobas.aemet.es: that request asks for the whole country and carries nothing about you or your place. You can add your own free AEMET OpenData key as a backup for when the website fails: it stays in your device's Keychain, is shared with your own Apple Watch, and is sent only to [AEMET OpenData](https://opendata.aemet.es). On Android, forecasts, warnings and UV come from AEMET OpenData with your key.
- **Apple Maps** draws the maps under the radar and under the singular weather reports on iPhone and iPad. They are centred on the weather radar or on Spain, not on you. If you move or zoom them, Apple receives requests for the area on screen.
- **MITECO**, the Ministry for the Ecological Transition, for air-quality (ICA) readings.
  [miteco.gob.es](https://www.miteco.gob.es)
- **Open-Meteo**, an open European weather API that serves the EU's Copernicus Atmosphere
  Monitoring Service (CAMS) data, for the hourly UV-index forecast. Only the selected
  municipality's centroid coordinates are sent, never your device's actual position, and the
  request carries no key, account, or identifier. [open-meteo.com](https://open-meteo.com)
- **News feeds.** The news card in the iPhone, iPad and Android apps downloads headlines
  straight from RTVE, AEMET, tiempo.com (Meteored, a commercial site) and
  aemetblog.es. The Android app also downloads their pictures. No location, key or account goes with the request, but each of them sees
  your IP address, as any website does. On iPhone and iPad you can turn the card
  off in Settings, and then these feeds are not requested. On Android there is no switch yet.

Your use of the data those agencies provide is governed by their own terms. Aura sends them
only what's needed to answer “what's the weather where I am” and reads the answer back.

## What actually leaves your device

Because the match happens on your device, each weather request from the phone and tablet
apps carries only an identifier or a town centroid, never your GPS position. Here is the
exact user data each one sends, with Madrid as the example:

```
// AEMET, a municipality ID, not a zip code: the ID AEMET keys its forecasts by.
28079

// AEMET, codes that follow from it: warning area, nearest weather station, nearest radar.
72  3195  TJV


// MITECO, the nearest air-quality station's ID (plus the day). No coordinates.
28079004#…

// CAMS / Copernicus (via Open-Meteo), a point near you, not your real position.
latitude=XX&longitude=YY
```

The beach, coast and mountain requests name a beach, a stretch of coast or a mountain area. Satellite images, surface charts and singular weather reports carry nothing about any place.

## Google Play Data safety

On Android, Google Play shows a Data safety section for every app, and Aura's is as small as
it can honestly be. Aura declares that it collects one thing, your approximate location, the
municipality, and only to fetch the forecast. That location is processed *ephemerally*: it
is used in memory to answer the request and never stored by me, because there is no server
to store it on. It is *not shared*: sending the place you picked to a weather service is a
user-initiated action you'd expect. All of it travels over an encrypted (HTTPS) connection.
Nothing else, no personal info, no identifiers, no analytics, no ads, is collected or
shared, because none of it exists in the app. On iOS the App Store privacy label says no data is
collected, since nothing reaches a server of mine.

## Aura on Pebble

The Pebble faces, watchapps and the Aura AEMET plugin have their own [privacy
policy](https://askmira.es/aura/pebble/privacy/). In short: no accounts of mine, no
analytics, and any position they send is rounded to a coarse location (about a kilometre).

## Tips and purchases

Aura has an optional tip jar, and nothing is locked behind it, the app is identical whether
or not you ever tip. Payments go through each platform's own billing (Apple's In-App
Purchases on iOS, Google Play Billing on Android), which collects the payment details
directly from you under that platform's terms. Aura never sees your card or bank details,
and it keeps no purchase history off your device. No financial information reaches me.

## Your data and your GDPR rights

Under the GDPR you have the right to access or delete the personal data an app holds about
you. With Aura there is almost nothing to act on, by design: I run no server and keep no
copy of anyone's data. An access request returns nothing I hold. To delete everything Aura
stores, uninstall the app or clear its storage, that removes the only copy, which lives
entirely on your device. If you want to ask anything about this, the contact below is the
place, and I'm the only person who reads it.

## Data that stays on your device

Cached forecasts, your chosen background theme, and last-used settings live on your device,
and nowhere else. They are not synced and never sent to me. An AEMET key, if you add one, is kept in the Keychain and passed only to your own Apple Watch. On iPhone and iPad, Aura can
also show notifications. They are off by default. If you turn them on, Aura creates them on
your device when a refresh finds a change, with no server of mine involved.

## Children's privacy

Aura is a general-audience weather app. It does not knowingly collect any data from anyone,
children included.

## Changes

If this policy ever changes, the update lands here with a new date at the top.

## Contact

Questions about privacy? Email me at aura@askmira.es or open an issue at
[github.com/mabaeyens/aura-apps/issues](https://github.com/mabaeyens/aura-apps/issues). You
can also visit the [support page](https://askmira.es/aura/support/).
