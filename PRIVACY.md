# Aura Privacy Policy

_Last updated: 2026-11-28_

Aura is a personal weather app for Spain. This policy is short because Aura collects almost
nothing, and none of it reaches me.

## The short version

- No account. No sign-up. No tracking. No analytics. No ads.
- No servers of mine. Aura talks only to Spain's official public data services and to one
  open-data source for the UV index. It never phones home to me, because there is no
  "Aura cloud".
- Your location is matched to your municipality entirely on your device. Only that
  municipality's public code (never your actual position) is sent to the official services
  to fetch its forecast. It is never linked to your identity, because there is no identity:
  Aura has no accounts.
- It's open source, so you can check every word of this for yourself:
  <https://github.com/mabaeyens/aura-apps>

## What data Aura collects

None that comes to me. Aura has no backend of mine, no analytics SDK, and no advertising. I
don't receive, store, or sell any of your data. I couldn't if I wanted to.

## Your location

If you grant location access ("While Using the App"), Aura takes a rough, kilometre-level fix
and, on your device, matches it to the nearest Spanish municipality from a list bundled in the
app, the same list you can pick from by hand. Only public identifiers then leave your device:
that municipality's official code (its INE code) is sent to AEMET, the code of the nearest
air-quality station to MITECO, and that municipality's centroid coordinates to Open-Meteo for
the hourly UV index, to fetch the forecast, the air reading, and the UV. Your actual
coordinates never leave your device, the request carries no name, account, or device
identifier that ties it to you, and Aura keeps no history of where you've been.

You can decline location access and Aura still works; you just choose the place yourself.

## The services Aura talks to

- **AEMET OpenData**, the Spanish State Meteorological Agency (Agencia Estatal de
  Meteorología), for forecasts, warnings, and UV. <https://opendata.aemet.es>
- **MITECO**, the Ministry for the Ecological Transition, for air-quality (ICA) readings.
  <https://www.miteco.gob.es>
- **Open-Meteo**, an open European weather API that serves the EU's Copernicus Atmosphere
  Monitoring Service (CAMS) data, for the hourly UV-index forecast. Only the selected
  municipality's centroid coordinates are sent, never your device's actual position, and the
  request carries no key, account, or identifier. <https://open-meteo.com>

Your use of the data those agencies provide is governed by their own terms. Aura sends them
only what's needed to answer "what's the weather where I am" and reads the answer back.

## Data that stays on your device

Cached forecasts, your chosen background theme, and last-used settings live on your device.
They are not synced anywhere and never sent to me. Aura can also show notifications. They are off by default. If you turn them on, Aura creates them on your device when a refresh finds a change, with no server of mine involved.

## Tips

Aura has an optional tip jar, and nothing is locked behind it: the app is identical whether or
not you ever tip. Payments go through Apple's In-App Purchases, which collects the payment
details directly from you. Aura never sees your card or bank details, and no financial
information reaches me.

## Children's privacy

Aura is a general-audience weather app. It does not knowingly collect any data from anyone,
children included.

## Changes

If this policy ever changes, the update lands here with a new date at the top.

## Contact

Questions about privacy? Open an issue at
<https://github.com/mabaeyens/aura-apps/issues>.
