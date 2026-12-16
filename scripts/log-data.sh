#!/usr/bin/env bash
# Appends every wind reading we have to one CSV per day (Melbourne local date): data/log/YYYY-MM-DD.csv
#   time_utc,source,id,name,lat,lon,kn,gust_kn,dir_deg
# sources: bom (measured), rgyc (beacon display), wu (Weather Underground, if enabled), openmeteo (model, hourly)
# Rows are de-duplicated on (time_utc, source, id), so re-running is safe and gaps backfill automatically.
# Also writes data/log/index.json (list of days) for the website.
set -u
cd "$(dirname "$0")/.."
export TZ=Australia/Melbourne
mkdir -p data/log
NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
: > /tmp/rows.txt

# jq filter: array of [t,source,id,name,lat,lon,kn,gust,dir] arrays on stdin -> "LOCALDATE|csv line"
TO_ROWS='.[] | select(.[0] != null and .[6] != null)
  | ((.[0]|fromdateiso8601|strflocaltime("%Y-%m-%d")) + "|" + (map(if . == null then "" else tostring end) | join(",")))'

# BOM stations (last 24 h of half-hourly readings each run)
[ -s data/bom.json ] && jq -r '[.stations[] | . as $s | $s.h[] | [.[0],"bom",$s.id,$s.name,$s.lat,$s.lon,.[1],.[2],.[3]]] | '"$TO_ROWS" data/bom.json >> /tmp/rows.txt

# RGYC beacon history
[ -s data/rgyc_hist.json ] && jq -r '[.[] | [.t,"rgyc","beacon10","RGYC No.10 Beacon",-38.12328,144.40202,.kn,.gust,.dir]] | '"$TO_ROWS" data/rgyc_hist.json >> /tmp/rows.txt

# Ports Victoria (Geelong Wilson Spit)
[ -s data/pv.json ] && jq -r '[.stations[] | . as $s | $s.h[] | [.[0],"pv",$s.id,$s.name,$s.lat,$s.lon,.[1],.[2],.[3]]] | '"$TO_ROWS" data/pv.json >> /tmp/rows.txt

# Weather Underground (only exists when WU_API_KEY is set)
[ -s data/wu.json ] && jq -r '[.stations[] | . as $s | $s.h[] | [.[0],"wu",$s.id,$s.name,$s.lat,$s.lon,.[1],.[2],.[3]]] | '"$TO_ROWS" data/wu.json >> /tmp/rows.txt

# Open-Meteo model (hourly, last ~24 h) for the same points as the map
POINTS="Geelong / Corio|-38.12|144.38
Mid Corio Bay|-38.20|144.48
Point Wilson (model)|-38.10|144.52
Clifton Springs|-38.17|144.62
Portarlington|-38.25|144.68
Bay centre-east|-38.15|144.72
Indented Head|-38.28|144.52
Barwon Heads|-38.30|144.35
Windy.app - Corio Bay|-38.14|144.34
Seabreeze - Corio / Point Henry|-38.09|144.43
WillyWeather - Rippleside|-38.1167|144.35
Windguru - Geelong|-38.15|144.46
WillyWeather - West Channel Pile|-38.2833|144.7667
Ports Victoria - Corio Bay|-38.07|144.66
BayWinds - Grovedale|-38.21|144.31"
LATS=$(echo "$POINTS" | cut -d'|' -f2 | paste -sd, -); LONS=$(echo "$POINTS" | cut -d'|' -f3 | paste -sd, -)
if om=$(curl -sf -m 30 "https://api.open-meteo.com/v1/forecast?latitude=$LATS&longitude=$LONS&hourly=wind_speed_10m,wind_gusts_10m,wind_direction_10m&past_days=1&forecast_days=1&wind_speed_unit=kn&timezone=UTC"); then
  names=$(echo "$POINTS" | cut -d'|' -f1 | jq -R . | jq -s -c .)
  echo "$om" | jq -r --argjson names "$names" --arg now "$NOW" '
    (if type=="array" then . else [.] end) as $all
    | [range(0; $all|length) as $i | $all[$i] as $o
       | range(0; $o.hourly.time|length) as $j
       | [($o.hourly.time[$j] + ":00Z"), "openmeteo", ("om" + ($i|tostring)), $names[$i], $o.latitude, $o.longitude,
          $o.hourly.wind_speed_10m[$j], $o.hourly.wind_gusts_10m[$j], $o.hourly.wind_direction_10m[$j]]
       | select(.[0] <= $now)] | '"$TO_ROWS" >> /tmp/rows.txt
else
  echo "Open-Meteo fetch failed: model rows skipped" >&2
fi

# Merge into the per-day files
HEADER="time_utc,source,id,name,lat,lon,kn,gust_kn,dir_deg"
for day in $(cut -d'|' -f1 /tmp/rows.txt | sort -u); do
  f="data/log/$day.csv"
  { [ -s "$f" ] && tail -n +2 "$f"; grep "^$day|" /tmp/rows.txt | cut -d'|' -f2-; } \
    | sort -t, -k1,1 -k2,2 -k3,3 -u > /tmp/day.body
  { echo "$HEADER"; cat /tmp/day.body; } > "$f"
  echo "$f: $(wc -l < /tmp/day.body) rows"
done
ls data/log/*.csv 2>/dev/null | sed 's#.*/##; s#\.csv$##' | sort | jq -R . | jq -s -c . > data/log/index.json
