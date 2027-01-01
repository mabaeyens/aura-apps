# App Store submission — metadata & custom product pages

Companion to the `aura-release` skill. That skill gets a signed build up to App Store Connect;
this file tracks the **App Store metadata** that lives in the ASC UI, not in the build — the parts
I set by hand when I promote a build to an App Store version and submit it for review.

App: **Aura · El tiempo** · bundle `com.mab.Aura` · ASC app id **6804193524** · primary locale `es-ES`,
also `en-US`. Live version: **1.3.0 (READY_FOR_SALE)**, confirmed via the ASC API 2026-10-10 (1.2.0, 1.1.1 and 1.0.0 are also READY_FOR_SALE). The 1.3.0 train is closed, so the next release needs a marketing-version bump. Keywords, description and What's New for 1.2.0 all match what was prepared in the
"1.2.0 submission" section below; the es-ES description typo and the "complications" keyword item
noted in the 1.1.0 log were both already resolved back in 1.1.1, and both are confirmed still correct
on the live 1.2.0 copy.

---

## Expanded keywords — APPLIED on 1.1.0 (build 6), submitted 2026-08-26

> **SUPERSEDED (historical plan).** The live keyword field is the 1.1.1 set (see the 1.1.1 log at
> the bottom): es-ES `AEMET,España,previsión,lluvia,UV,calidad aire,avisos,alertas,radar,widget,reloj,sol,complicaciones`
> and en-US `weather,Spain,AEMET,forecast,rain,UV,air quality,warnings,alerts,radar,widget,watch,sun,complication`.
> For the 1.2.0 keyword decision see the **1.2.0 submission** section at the end. This section is kept
> only for the reasoning behind the original expansion.

> Status: done. Staged and submitted with build 6 on 2026-08-26 (state WAITING_FOR_REVIEW).
> Change from the original plan: es-ES uses the Spanish set below; en-US instead got an
> English-optimised set, since the app is now sold worldwide and English users search English words:
> `weather,Spain,AEMET,forecast,rain,UV,air quality,warnings,alerts,radar,widget,watch,sun` (87/100).
> The rest of this section is kept for reference.

**Why this was parked (historical):** keywords are *version metadata*. They can't be edited on the live 1.0.0 page
(that field is locked once Ready for Distribution), and keywords are **not** in the edit-without-review
set (only promotional text is). Changing them needs a **new version + App Review**. A new iOS version
needs a build anyway, so I fold this into the next release instead of a standalone submission — 1.0.0
stays for sale throughout, no downtime.

**When I cut the next version (via `aura-release`), before submitting: replace the keyword field on
BOTH localizations (`es-ES` and `en-US`) with this — no space after commas (spaces cost characters):**

```
AEMET,España,meteorología,previsión,lluvia,UV,calidad aire,avisos,alertas,radar,widget,reloj,sol
```

(96 / 100 chars.)

- **New vs the current 12** (`tiempo, clima, AEMET, meteorología, previsión, lluvia, UV, calidad aire,
  España, pronóstico, sol, luna`): **avisos, alertas, radar, widget, reloj** — the terms the custom
  product pages need to differentiate by angle.
- **Dropped:** `tiempo` (already in the app name "Aura · El tiempo", so Apple indexes it — repeating
  wastes characters), `clima` and `pronóstico` (redundant with `previsión`). `luna` didn't fit under 100.

---

## Availability — worldwide except China (DONE 2026-08-26, toggled in the ASC UI)

Decision: available in all ~174 territories, China mainland excluded (avoids ICP filing / local-entity
requirements). No new paperwork: the paid-apps agreement, tax/banking, export compliance and EU DSA
trader status were all cleared for the Spain launch.

**Must be set in the ASC UI, not the API.** The App Store Connect API's `appAvailabilities` resource
allows only CREATE and GET, and one already exists from the 1.0.0 setup, so it cannot be changed via
the API (confirmed 2026-08-26: POST returns "already exists", PATCH returns 403 "does not allow UPDATE").
Do it under App Store version > Pricing and Availability > Availability: select all, deselect China
mainland, Save. App-level and review-free, effective immediately on the live app.

## Listing URLs — own domain, not GitHub (both pages live)

Point the listing at askmira.es pages instead of a raw GitHub markdown viewer. All three destinations
exist and are deployed:

| ASC field | Set to | Replaces |
|---|---|---|
| Support URL | `https://askmira.es/aura/soporte` | (the 1.5 fix — already set) |
| Marketing URL | `https://askmira.es/aura` | (empty / GitHub repo) |
| Privacy Policy URL | `https://askmira.es/aura/privacidad` | the GitHub-rendered `PRIVACY.md` |

- All three are **app-level** ASC fields, editable without a new version or review, so the Marketing and
  Privacy URLs can be swapped in **anytime** — no need to wait for the next build.
- `aura/privacidad` is a hosted bilingual (ES/EN) privacy page (last updated 22 Aug 2026), so it reads
  far better than GitHub's file viewer and won't 404 if the repo is ever made private.

---

## Custom product pages (created 2026-08-24, via the ASC API)

Four CPPs exist, all `PREPARE_FOR_SUBMISSION`, both locales, **promotional text set, no screenshots,
nothing submitted**. The marketing art (CARROT-style living-sky screenshots) is still parked — full
plan lives in mira-web `notes/aura-custom-product-page.md` (gitignored, local). Reference names + URLs:

| Page | `ppid` (URL = `…/id6804193524?ppid=<ppid>`) |
|---|---|
| Widgets | `b74d293f-cd98-46a8-a48c-4ce675492b23` |
| Avisos oficiales (CAP) | `d431b8e7-f876-457a-a2f9-9eda1c2b4149` |
| Apple Watch | `6ad58e23-b7b0-4ec7-ad78-7fea652b1b3c` |
| Datos oficiales AEMET | `7d5eab58-c116-4ada-88b4-b7aea29d9968` |

### Promotional text already set (≤170 chars, per locale)

- **Widgets** — ES: *Widgets de inicio y pantalla de bloqueo con los datos oficiales de AEMET, configurables por lugar guardado. Sin servidores, sin cuenta: tu clave vive en el dispositivo.* · EN: *Home & Lock Screen weather widgets for Spain, from AEMET's official data — configurable per saved place, no backend, no account. Your key stays on device.*
- **Avisos (CAP)** — ES: *Avisos oficiales CAP de AEMET, asignados a cada lugar guardado por provincia. Y la temperatura real observada en la estación de AEMET más cercana.* · EN: *Official CAP weather warnings for Spain, matched to each saved place by province — plus real observed temperatures from the nearest AEMET station.*
- **Apple Watch** — ES: *El tiempo de AEMET en la muñeca: app de Apple Watch y complicaciones de UV, lluvia, viento, sol y avisos, en cualquier esfera y sobre el cielo vivo.* · EN: *AEMET weather on your wrist: an Apple Watch app and complications for UV, rain, wind, sun and warnings — on any face, over the living sky.*
- **Datos oficiales AEMET** — ES: *Datos oficiales de AEMET, sin intermediarios: predicción, sol y luna, calidad del aire y radar. Privado por diseño, tu clave vive solo en tu dispositivo.* · EN: *Official AEMET data, no middleman: forecast, sun & moon, air quality and radar. Private by design — your API key lives only on your device.*

### CPP keyword selection — do AFTER the expanded keywords are approved

CPP keywords are **checkboxes drawn from the app's latest approved version keyword field**, so these
can only be ticked once the expanded list above ships and is approved. Then, per page (unique combo
each, each led by its differentiator), tick:

- **Widgets:** widget, previsión, lluvia, sol, España
- **Avisos (CAP):** avisos, alertas, AEMET, lluvia, España
- **Apple Watch:** reloj, UV, sol, meteorología, España
- **Datos oficiales AEMET:** AEMET, radar, calidad aire, meteorología, previsión

Then submit each CPP for its own (quick, independent) review — the `ppid` URLs don't change.

---

## Order of operations at next release

**Important:** `aura-release` (or an Xcode Organizer distribution) only gets the signed build to
**TestFlight**. It does **not** create the App Store version, so a `VALID` build alone shows nothing
to submit. Creating and preparing the App Store version is a separate, scripted API step, and it is
**part of the release process**, not an afterthought:

1. `aura-release <version>` (or Organizer) → build up to ASC, processed to `VALID` in TestFlight.
   **Does not create an App Store version.**
2. **Create + prepare the App Store version via the ASC API** (one script): POST the new `X.Y.Z` iOS
   version, attach the build, set **What's New** (both locales), and set the **App Review notes**.
   Keywords, description, URLs and promotional text carry forward from the prior version
   automatically — verify the keywords match the intended set. The version lands in
   `PREPARE_FOR_SUBMISSION`. A pre-existing review-detail record carries the review contact fields
   forward; if none exists, create one and copy the contact fields from the previous version.
3. **Review** in the ASC UI, then **Submit for Review**. The live version stays for sale until approved.
4. **Record the submission** in a `## X.Y.Z submission` log entry at the bottom of this file (what was
   set, final state) — this is the durable record and closes the release.
5. Once approved, **tick each CPP's keyword set** (table above) and add screenshots when the art is
   ready → submit each CPP.

## Notes

- Screenshots: up to 10 per size; **app previews are videos** (15–30 s, ≤3/size) — none yet, skip them.
- CPPs never rotate; each is a fixed-URL destination (or surfaces in search via its unique keywords).
  Automatic traffic-splitting would be **Product Page Optimization**, a separate feature — not set up.
- Everything above was done with the shared ASC API key (the `aura-release` credentials); no keyword
  or default-listing metadata on the live 1.0.0 was touched.

---

## 1.1.0 submission log (2026-08-26)

Done via the ASC API (all on the 1.1.0 version / its editable appInfo, so nothing on live 1.0.0 changed):

- Version 1.1.0 (build 6) created and build attached.
- Keywords: es-ES Spanish 13-term set; en-US English-optimised set (see the keywords section).
- What's New: Spanish and English, describing the 1.1.0 changes (guideline 2.3.12).
- Marketing + Support URLs: en-US moved off GitHub to askmira.es (es-ES was already correct).
- Privacy Policy URL: both locales moved to askmira.es/aura/privacidad (on the editable appInfo).
- Description: added a coverage line to both locales ("Coverage: Spain, using official AEMET data.").
- Reviewer notes: added one line explaining the app is intentionally available worldwide though coverage is Spain-only. API key left untouched.
- Submitted for review: state WAITING_FOR_REVIEW.

Still to do by hand:

- Territory availability -> worldwide except China, in the ASC UI (API cannot change it; see the Availability section).
- CPP keywords + marketing art: after 1.1.0 is approved (unchanged from the plan above).
- Keyword idea for the NEXT version: add "complications" (I search that term myself). The keyword
  field is the only search-indexed lever besides the app name and subtitle; description text is NOT
  indexed, so putting it only in the description does nothing for search. Fit check against the 100-char
  limit: en-US has room for the singular `complication` (12 chars) at exactly 100/100 with nothing
  dropped; the plural `complications` (13) needs one weak term dropped (e.g. `radar`). es-ES
  `complicaciones` (14) does not fit the current 96/100 string, so swap a weaker term for it (e.g. drop
  `meteorología` -> ~98/100). Can't be changed now (1.1.0 is locked in review); fold into the next build.
- Known minor typo still in the es-ES description ("un \"no pasa nada\" no hay ninguno", missing "cuando"); left as-is because 1.1.0 was already submitted. Fix in a future version.

## 1.1.1 submission staged (2026-08-27)

Build 6 was developer-rejected and 1.1.0 never went public, so the 1.1.0 version record (state DEVELOPER_REJECTED) was reused as the editable slot and renamed to 1.1.1 rather than creating a second in-progress version. 1.0.0 stayed READY_FOR_SALE throughout. Done via the ASC API (draft only, nothing submitted):

- Version renamed 1.1.0 -> 1.1.1; build 7 (1.1.1) archived, uploaded and attached; state PREPARE_FOR_SUBMISSION.
- Keywords swapped in both locales to add the complication term: es-ES `AEMET,España,previsión,lluvia,UV,calidad aire,avisos,alertas,radar,widget,reloj,sol,complicaciones` (98/100, dropped `meteorología`); en-US `weather,Spain,AEMET,forecast,rain,UV,air quality,warnings,alerts,radar,widget,watch,sun,complication` (100/100). This clears the "keyword idea for the NEXT version" follow-up above.
- Description: the compliance rewrite (open-data framing, source URLs, non-official disclaimer). The es-ES "cuando no pasa nada" typo is fixed in this copy, clearing that follow-up too.
- What's New (2.3.12): ES + EN, the four 1.1.1 fixes (Hoy current-hour, uniform values, wind-complication colour, About disclaimer).
- Promotional text set on both locales (was empty): open-data framing, no "oficial"/superiority, no em-dashes. Editable anytime without review.
- Submitted for review 2026-08-27: state WAITING_FOR_REVIEW. The submission also committed the shared appInfo Privacy Policy URL change (both locales) from the GitHub blob to https://askmira.es/aura/privacidad (verified live, HTTP 200); ASC flags it as a shared-info change that propagates to other platforms on the next version.
- The three tip IAPs (com.mab.Aura.tip.small/medium/large, consumables) are APPROVED and unchanged, so they are not part of this version submission and stay live.

Still to do by hand: the CPP keyword ticks + marketing art still wait until an update is approved.

## 1.2.0 submission (prepared via API 2026-08-30)

> **Status: PREPARED, not yet submitted.** The 1.2.0 iOS version exists on ASC in
> `PREPARE_FOR_SUBMISSION` (id `b59e88a3-9b63-4210-8c88-f6d3650436c2`) with everything set below;
> it awaits my review + **Submit for Review** in the ASC UI. Live 1.1.1 untouched.
>
> Done via the ASC API on 2026-08-30 (shared aura-release credentials):
> - Version 1.2.0 (IOS) created; **build 8** attached (build 8 `VALID` in TestFlight, uploaded via Xcode Organizer after a signing-cert incident; see the aura-release Step 1.5 preflight cert check added the same day).
> - **What's New** set both locales (es-ES 1045 chars, en-US 958 chars); the copy is in this section.
> - **App Review notes** set (700 chars; contact fields + `demoAccountRequired=false` carried from 1.1.1's review detail).
> - **Keywords carried forward unchanged** and verified: es-ES `…,complicaciones` (98/100), en-US `…,complication` (100/100). Description, URLs and promotional text carried forward too.
> - Build side already recorded: `CHANGELOG.md` v1.2.0, git tag `v1.2.0`, GitHub release, TestFlight "What to Test" note, build 6 expired.
>
> **Still to do by hand:** review both What's New in the UI, optionally add screenshots of the two new cards (existing shots carry forward), then **Submit for Review**. After approval, the CPP keyword ticks + marketing art (unchanged from the plan above).

Marketing version **1.2.0**, build **8** (up from 1.1.1 / build 7). Feature batch: two new AEMET
national cards on iPhone and iPad (surface analysis map + national text forecast), full device-language
localization, and the day-change current-conditions fix carried to the Lock Screen and Watch. Full
customer copy is in `CHANGELOG.md`. `aura-release 1.2.0` bumps the build, archives, uploads and tags;
everything below is the ASC-side metadata to set by hand once the build is up.

### 0. Version slot: CONFIRMED clean (verified via ASC API 2026-08-30)

ASC shows **1.1.1 (build 7) is live (READY_FOR_SALE)**, above 1.0.0. There is no 1.1.2 record on ASC
(despite an assumption it had shipped — it was never cut, or was a mix-up with 1.1.1). Highest build on
ASC is 7, so:
- **1.2.0 is a clean new version.** Create it fresh (no slot reuse), attach build **8** (7 + 1), set the metadata below. 1.1.1 stays live until 1.2.0 is approved.

### 1. Keywords: no change (carry the 1.1.1 set forward)

Recommendation: keep the 1.1.1 keyword field unchanged for 1.2.0. It is already maxed and well-targeted
(es-ES 98/100, en-US 100/100), and the two new cards are depth features, not search-acquisition drivers,
so no term earns a swap. en-US has zero headroom to add anything without dropping a stronger term.

Future candidates, only if a slot ever frees: es-ES `mapa` / `isobaras` / `análisis` (weather-map intent;
e.g. drop `sol` to add `mapa` = 99/100), en-US `surface` / `isobars`. Parked, not applied.

### 2. What's New (guideline 2.3.12), both locales

**es-ES**
```
Novedades:

• Dos tarjetas nuevas en iPhone y iPad, con datos nacionales de AEMET: el mapa del análisis de superficie (isobaras, centros de presión y frentes, con zoom y leyenda) y la predicción en texto redactada por AEMET, con hoy en la tarjeta y los próximos cuatro días a un toque.
• La interfaz sigue ahora el idioma del dispositivo. En un dispositivo no configurado en español, la app, la configuración del widget y el reloj se muestran en inglés, mientras la predicción conserva las palabras de AEMET.
• La temperatura y el cielo actuales se calculan en el momento de mirar, así que un dato guardado ayer ya no muestra el tiempo de ayer. También en la pantalla de bloqueo y en las complicaciones del reloj.
• La tarjeta de la estación más cercana solo aparece cuando su lectura es realmente reciente.
• Los widgets avisan cuando sus datos están desactualizados, actualizan su ubicación cuando hace falta y recuperan un sitio que se quedaba sin dato.
• Nueva página de ayuda que explica cómo de reciente es cada dato y cuándo se actualiza.
```

**en-US**
```
What's new:

• Two new cards on iPhone and iPad, from AEMET's national products: a surface analysis map (isobars, pressure centers and fronts, with zoom and a legend) and the national text forecast written by AEMET's forecasters, with today on the card and the next four days a tap away.
• The interface now follows your device language. On a non-Spanish device the app, the widget setup and the Watch read in English, while the forecast keeps AEMET's own Spanish wording.
• Current temperature and sky are worked out the moment you look, so a reading cached yesterday no longer shows yesterday's weather. This now covers the Lock Screen and the Watch complications too.
• The nearest-station card only appears when its reading is genuinely recent.
• Widgets flag when their data is stale, refresh their own location when needed, and recover a location that was stuck with no reading.
• A new help page explains how fresh each reading is and when it updates.
```

### 3. Reviewer notes

```
Aura shows Spain's public weather from AEMET open data. No account, no login.

On first run the app asks for a free AEMET OpenData API key and explains where to obtain it (opendata.aemet.es); this is unchanged from previously approved builds. A demo key can be provided on request.

New in this build: two informational cards on iPhone and iPad built from AEMET's official national products, a surface analysis map and a national text forecast. Both are read-only official open data. The About screen states that Aura is an independent app and does not represent any government entity.

All forecast content is free to view. Tips remain optional in-app purchases and are not required for any feature.
```

### 4. Everything else carries forward unchanged

- Description, Marketing / Support / Privacy URLs (askmira.es), availability (worldwide except China), and promotional text are all already correct from 1.1.1 and need no edit.
- Promotional text is editable without review anytime, if wanted.
- CPP keyword ticks + marketing art: still parked until an update is approved (unchanged from the plan above). The two new cards could seed a fifth CPP later, but that is post-approval work, not part of 1.2.0.

## 1.3.0 submission (prepared via API, submitted by hand 2026-09-10)

> **Status: SUBMITTED.** The 1.3.0 iOS version (id `6f4422ac-28b9-4cef-bd40-37d40a626ff0`) is
> **WAITING_FOR_REVIEW**, confirmed via the ASC API 2026-09-10. Live 1.2.0 stays for sale until
> 1.3.0 is approved.
>
> Done via the ASC API on 2026-09-10 (shared aura-release credentials):
> - Version 1.3.0 (IOS) created with build 1 attached directly on creation (build 1 `VALID` in
>   TestFlight, uploaded the same day).
> - **What's New** set both locales (es-ES 574 chars, en-US 494 chars); the copy is in this section.
> - **App Review notes** updated (819 chars; contact fields carried forward automatically from
>   1.2.0's review detail, only the notes text itself needed a rewrite for this build's changes).
> - **Keywords carried forward unchanged** and verified: es-ES `…,complicaciones` (98/100), en-US
>   `…,complication` (100/100). Description, URLs and promotional text carried forward too, seeded
>   automatically on version creation with no explicit copy step needed.
>
> **Submit for Review could not be done via the API**: `POST /v1/appStoreVersionSubmissions`
> returned `403 FORBIDDEN_ERROR`, "The resource 'appStoreVersionSubmissions' does not allow
> 'CREATE'. Allowed operation is: DELETE." The shared key's role does not carry submission rights
> (this matches every prior release in this file too, despite some being filed under a "Done via
> the ASC API" heading: the actual Submit-for-Review click has always been a manual ASC UI step,
> confirmed now rather than assumed). Submitted by hand in the ASC UI.

Marketing version **1.3.0**, build **1** (a new minor train, reset from 1.2.0 / build 8). Feature
batch: an Apple Watch tap-to-refresh button (the Digital Crown/swipe gesture is unreliable on real
hardware), Watch last-updated/key-status feedback, a confirmed-reliable Watch background
auto-refresh, and clearer day headers on the national forecast sheet's segments. Full customer copy
is in `CHANGELOG.md`.

### What's New copy, both locales

**es-ES**
```
Novedades:

• El Apple Watch ahora tiene un botón «Actualizar ahora», ya que el gesto de deslizar o girar la Corona Digital no siempre actualiza los datos en un reloj real.
• El reloj muestra la hora de la última actualización y si tiene guardada la clave de AEMET.
• La actualización en segundo plano del reloj funciona de forma fiable, así que la complicación se mantiene al día aunque no levantes la muñeca.
• En la predicción general de AEMET, cada segmento (Hoy, Mañana, Pasado mañana) muestra ahora un título claro, en vez de aparecer todo seguido en un único párrafo.
```

**en-US**
```
What's new:

• The Apple Watch app now has a "Refresh now" button, since the swipe or Digital Crown gesture doesn't always update data on real hardware.
• The Watch shows when it last updated and whether it has a saved AEMET key.
• The Watch's background refresh now works reliably, so the complication stays current even without raising your wrist.
• In AEMET's national forecast, each segment (Hoy, Mañana, Pasado mañana) now shows a clear header instead of running together as one paragraph.
```

## 1.4.0 submission (2026-10-17)

> **Status: SUBMITTED.** The 1.4.0 iOS version (id `eb0fac98-9e23-49d6-941e-4c0cf38b41d7`) is **WAITING_FOR_REVIEW**, confirmed via the ASC API 2026-10-17. Live 1.3.0 stays for sale until 1.4.0 is approved.
>
> Done via the ASC API with the shared aura-release credentials:
> - Version 1.4.0 (IOS) created with build 1 (uploaded 2026-10-10, `VALID`) attached on creation, release type AFTER_APPROVAL.
> - **What's New** set in both locales (es-ES 899 chars, en-US 764 chars), from the `CHANGELOG.md` v1.4.0 entry.
> - **App Review notes** rewritten (730 chars); contact fields carried forward from 1.3.0.
> - Keywords, description, URLs and promotional text carried forward unchanged.
> - **Submitted through the API this time.** `POST /v1/reviewSubmissions` (platform IOS), then `POST /v1/reviewSubmissionItems` with the version, then `PATCH /v1/reviewSubmissions/{id}` with `submitted: true`. This works with the shared key, unlike the legacy `appStoreVersionSubmissions` endpoint that returned 403 for 1.3.0. No manual UI click needed.


## 2.0.0 submission (2027-01-01)

> **Status: SUBMITTED.** The 2.0.0 iOS version (id `1a72eadc-e3cb-4ba7-91f0-edbf450c1d1a`) is **WAITING_FOR_REVIEW** with build 2, release type **MANUAL**. Live 1.5.0 stays for sale until 2.0.0 is approved and released by hand.

- What's New, description, keywords and App Review notes rewritten for the keyless default, in es-ES and en-US.
- Screenshots: radar and beach added on iPhone; radar, satellite and beach added on iPad. Watch set unchanged.
- Submitted through the API (`reviewSubmissions`, `reviewSubmissionItems`, then `submitted: true`).
- On approval: release, merge `2.0.0` into `main`, apply the mira-web patch, tag `v2.0.0` and create the GitHub release.
