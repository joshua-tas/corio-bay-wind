# Corio Bay wind

**Live site: <https://joshua-tas.github.io/corio-bay-wind/>**

Live wind map for Corio Bay and Geelong, Victoria: an arrow for every station pointing downwind, the speed in knots above it, coloured white → blue (14 kn) → red (28+ kn).
Tap a station for the average, gust and direction with a 24-hour and a last-hour graph. Layers can be switched on and off from the **Layers** button.
It also shows the Royal Geelong Yacht Club No. 10 Beacon, with the club's live display image when no reading is available.

On an iPhone: open the link in Safari → Share → **Add to Home Screen** for a full-screen app.

## Data sources

| Layer | Source | Access | Update |
|---|---|---|---|
| RGYC No. 10 Beacon (Hopetoun #10) | [Royal Geelong Yacht Club display](https://rgyc.com.au/wind/10_beacon.htm) | the Action reads the club's display image (OCR) about every 15 min; the club's server sometimes blocks it, and then the page shows the live image and the last good reading | ~15 min |
| BOM stations (6: Geelong Racecourse, Point Wilson, Avalon, South Channel Island, Fawkner Beacon, Aireys Inlet) | [Bureau of Meteorology](https://www.bom.gov.au/vic/observations/vicall.shtml) | fetched by the Action | half-hourly |
| Ports Victoria – Geelong (Wilson Spit) | [Ports Victoria](https://ports.vic.gov.au/boating-and-events/tides-waves-winds-weather/) via OMC PortWeather | fetched by the Action | ~10 min |
| Weather Underground station (optional) | [Weather Underground](https://www.wunderground.com/) | inactive until a personal API key is added as the repository secret `WU_API_KEY` | – |
| Open-Meteo wind model grid (8 points) and 6 link-only sites (Windy.app, Seabreeze, WillyWeather, Windguru, BayWinds) | [Open-Meteo](https://open-meteo.com/) | live in the browser | hourly (model) |

Readings are the property of the organisations above; this project only displays them. Model layers are estimates, not measurements.

## How it works

- Static site (`index.html`, no server); stations and positions are set at the top of `index.html`, the Action scripts are in `scripts/`.
- A GitHub Action ([`update-wind.yml`](.github/workflows/update-wind.yml)) samples the sources about every 5 minutes. It runs for ~55 minutes and then starts itself again; the 30-minute cron line is only a safety net.
- Sources that block browsers (e.g. BOM) are fetched by the Action into `data/*.json`; sources with open access are read live in the browser.

## Historical data

Every reading is stored in [`data/log/`](data/log/) as one CSV per local day (`YYYY-MM-DD.csv`, time zone Australia/Melbourne for the day boundary):

`time_utc,source,id,name,lat,lon,kn,gust_kn,dir_deg`

Direction is where the wind blows **from**, in degrees. Sources: `bom`, `rgyc` (beacon), `pv` (Ports Victoria), `wu` (if enabled), `openmeteo` (model). Rows are de-duplicated, so gaps fill in when a source catches up. The Layers panel on the site lists the days and links to each file.

## Run locally

```
python3 -m http.server 8000      # then open http://127.0.0.1:8000
bash scripts/update-data.sh && bash scripts/fetch-pv.sh && bash scripts/log-data.sh   # fetch + log once (needs curl, jq; the beacon reader also needs tesseract and ImageMagick)
```

## Other sites in this family

- [Derwent / Hobart wind](https://joshua-tas.github.io/derwent-wind/) – Tasmania
- [Port Dalrymple wind](https://joshua-tas.github.io/port-dalrymple-wind/) – Tamar River, Tasmania
- [Port Phillip wind](https://joshua-tas.github.io/port-phillip-wind/) – Port Phillip Bay, Victoria
