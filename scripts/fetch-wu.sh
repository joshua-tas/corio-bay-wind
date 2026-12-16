#!/usr/bin/env bash
# Weather Underground personal weather stations -> data/wu.json (latest + rolling 24 h history).
# Uses The Weather Company's official PWS API with YOUR OWN key, passed as the WU_API_KEY secret.
# Free keys are issued to people who run a station on wunderground.com (member > API keys).
# Never put the key in a file: the site is public.
set -u
cd "$(dirname "$0")/.."
mkdir -p data
if [ -z "${WU_API_KEY:-}" ]; then echo "WU_API_KEY not set: skipping Weather Underground"; exit 0; fi
NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
[ -s data/wu.json ] || echo '{"stations":[]}' > data/wu.json
echo '[]' > /tmp/wu_new.json
while IFS='|' read -r id name lat lon; do
  case "$id" in ''|\#*) continue;; esac
  j=$(curl -sf -m 25 "https://api.weather.com/v2/pws/observations/current?stationId=$id&format=json&units=m&apiKey=$WU_API_KEY") \
    || { echo "WU $id failed (bad key, offline station or rate limit)" >&2; continue; }
  cur=$(echo "$j" | jq -c --arg id "$id" --arg name "$name" --argjson lat "$lat" --argjson lon "$lon" '
    .observations[0] as $o
    | def kn: if . == null then null else (. / 1.852 * 10 | round / 10) end;
      {id:$id, name:$name, lat:$lat, lon:$lon,
       kn:($o.metric.windSpeed|kn), gust:($o.metric.windGust|kn), dir:$o.winddir, time:$o.obsTimeUtc}') || continue
  echo "$cur" | jq -e '.kn != null and .time != null' >/dev/null 2>&1 || { echo "WU $id: no wind reading" >&2; continue; }
  jq -c -n --argjson cur "$cur" --slurpfile prev data/wu.json --arg now "$NOW" '
    ($prev[0].stations // [] | map(select(.id==$cur.id)) | .[0].h // []) as $h
    | $cur + {h: (($h + [[$cur.time,$cur.kn,$cur.gust,$cur.dir]]) | unique_by(.[0])
        | map(select(.[0] > (($now|fromdateiso8601) - 90000 | todateiso8601))))}' \
    | jq -s --slurpfile acc /tmp/wu_new.json '$acc[0] + .' > /tmp/wu_next.json && mv /tmp/wu_next.json /tmp/wu_new.json
done < scripts/wu-stations.txt
jq -c --arg now "$NOW" '{updated:$now,stations:.}' /tmp/wu_new.json > data/wu.json
echo "wu.json: $(jq '.stations|length' data/wu.json) stations"
