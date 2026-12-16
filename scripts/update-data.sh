#!/usr/bin/env bash
# Writes data/bom.json (BOM coastal stations) and data/rgyc.json (RGYC No.10 Beacon, via OCR).
# Needs: curl, jq. Optional for beacon: imagemagick (convert/magick) + tesseract.
set -u
cd "$(dirname "$0")/.."
mkdir -p data
UA="Mozilla/5.0 (corio-wind-dashboard)"
NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# ---- BOM stations: id|name|lat|lon ----
STATIONS="94857|Geelong Racecourse|-38.175|144.371
94847|Point Wilson|-38.102|144.543
94854|Avalon|-38.039|144.475
94853|South Channel Island|-38.309|144.813
95872|Fawkner Beacon|-37.863|144.923
94846|Aireys Inlet|-38.458|144.100"
echo '[]' > /tmp/bom_stations.json
while IFS='|' read -r id name lat lon; do
  j=$(curl -sf -m 25 -A "$UA" "https://www.bom.gov.au/fwo/IDV60701/IDV60701.$id.json") || { echo "BOM $id failed" >&2; continue; }
  echo "$j" | jq --arg id "$id" --arg name "$name" --argjson lat "$lat" --argjson lon "$lon" '
    .observations.data[0] as $d
    | {id:$id,name:$name,lat:$lat,lon:$lon,
       dir:({"N":0,"NNE":22.5,"NE":45,"ENE":67.5,"E":90,"ESE":112.5,"SE":135,"SSE":157.5,"S":180,"SSW":202.5,"SW":225,"WSW":247.5,"W":270,"WNW":292.5,"NW":315,"NNW":337.5}[$d.wind_dir] // null),
       kn:$d.wind_spd_kt, gust:$d.gust_kt,
       time:(($d.aifstime_utc // "") | if length==14 then "\(.[0:4])-\(.[4:6])-\(.[6:8])T\(.[8:10]):\(.[10:12]):\(.[12:14])Z" else null end)}' \
    | jq -s --slurpfile acc /tmp/bom_stations.json '$acc[0] + .' > /tmp/bom_next.json && mv /tmp/bom_next.json /tmp/bom_stations.json
done <<< "$STATIONS"
jq --arg now "$NOW" '{updated:$now,stations:.}' /tmp/bom_stations.json > data/bom.json
echo "bom.json: $(jq '.stations|length' data/bom.json) stations"

# ---- RGYC beacon via OCR of the club's display image (798x584 screenshot) ----
IM=$(command -v magick || command -v convert || true)
if [ -z "$IM" ] || ! command -v tesseract >/dev/null; then
  echo "imagemagick/tesseract missing: skipping beacon OCR"; exit 0
fi
curl -sf -m 25 -A "$UA" -D /tmp/rg.h -o /tmp/rg.jpg "https://rgyc.com.au/wind/10_beacon.jpg" || { echo '{"ok":false,"reason":"download failed"}' > data/rgyc.json; exit 0; }
LM=$(grep -i '^last-modified:' /tmp/rg.h | cut -d' ' -f2- | tr -d '\r')
TIME=$(date -u -d "$LM" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo "$NOW")
ocr(){ # x y w h whitelist
  $IM /tmp/rg.jpg -crop "$3x$4+$1+$2" +repage -colorspace Gray -resize 500% -threshold 55% -bordercolor white -border 20 /tmp/c.png
  tesseract /tmp/c.png - --psm 7 -c tessedit_char_whitelist="$5" 2>/dev/null | tr -d ' \n'; }
KN=$(ocr 612 151 68 25 0123456789.)
DIR=$(ocr 612 180 52 25 0123456789)
if echo "$KN" | grep -Eq '^[0-9]{1,2}\.[0-9]$' && echo "$DIR" | grep -Eq '^[0-9]{3}$' && [ "$DIR" -le 360 ]; then
  jq -n --argjson kn "$KN" --argjson dir "$((10#$DIR))" --arg t "$TIME" '{ok:true,kn:$kn,dir:$dir,time:$t}' > data/rgyc.json
else
  jq -n --arg kn "$KN" --arg dir "$DIR" --arg t "$TIME" '{ok:false,reason:"unreadable",raw_kn:$kn,raw_dir:$dir,time:$t}' > data/rgyc.json
fi
cat data/rgyc.json

# ---- temporary debug output (remove once OCR works) ----
{ echo "IM=$IM"; $IM -version | head -1; tesseract --version 2>&1 | head -2; file /tmp/rg.jpg; ls -l /tmp/rg.jpg /tmp/c.png;
  echo "--- tess on last crop (dir):"; tesseract /tmp/c.png - --psm 7 -c tessedit_char_whitelist=0123456789 2>&1; } > data/debug.txt 2>&1
cp /tmp/rg.jpg data/debug.jpg; cp /tmp/c.png data/debug_crop.png
