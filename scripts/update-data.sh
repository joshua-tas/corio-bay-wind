#!/usr/bin/env bash
# Writes data/bom.json (BOM coastal stations) and data/rgyc.json (RGYC No.10 Beacon, read from the club's display image).
# Needs: curl, jq. For the beacon: imagemagick (magick/convert), tesseract, awk.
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

# ---- RGYC beacon: read the club's 798x584 display screenshot ----
# The "Wind Speed"/"Head (True)" boxes are often blank, so there are two readers:
#  1) the boxes (speed + true heading, exact) when they are filled;
#  2) otherwise the big red knots number in the dial (OCR) and the red wedge angle on the dial ring (about +/-5 deg).
IM=$(command -v magick || command -v convert || true)
if [ -z "$IM" ] || ! command -v tesseract >/dev/null; then
  echo "imagemagick/tesseract missing: skipping beacon OCR"; exit 0
fi
ocr(){ # file whitelist
  tesseract "$1" - --psm 7 -c tessedit_char_whitelist="$2" 2>/dev/null | tr -d ' \n'; }
box(){ # x y w h whitelist
  $IM /tmp/rg.jpg -crop "$3x$4+$1+$2" +repage -colorspace Gray -resize 500% -threshold 55% -bordercolor white -border 20 /tmp/c.png; ocr /tmp/c.png "$5"; }
bignum(){ # red-on-black centre number
  $IM /tmp/rg.jpg -crop 130x60+142+190 +repage -channel R -separate -negate -resize 500% -threshold 60% -bordercolor white -border 20 /tmp/c.png; ocr /tmp/c.png 0123456789.; }
wedge(){ # compass degrees of the red wedge on the dial ring (dial centre ~ 206,253)
  $IM /tmp/rg.jpg -crop 320x320+46+93 +repage -fx 'r>0.78&&g<0.3&&b<0.3?1:0' -colorspace Gray -depth 8 txt:- | awk -v cx=160 -v cy=160 '
    NR>1 { split($1,a,","); x=a[1]; y=a[2]+0; v=$2; gsub(/[^0-9]/,"",v);
      if (v+0>128) { dx=x-cx; dy=y-cy; r=sqrt(dx*dx+dy*dy); if (r>100 && r<142) { sx+=dx; sy+=dy; n++ } } }
    END { if (n>20) { a=atan2(sx,-sy)*180/3.14159265; if (a<0) a+=360; printf "%d", a+0.5 } }'; }
okkn(){ echo "$1" | grep -Eq '^[0-9]{1,2}\.[0-9]$'; }
okdir(){ echo "$1" | grep -Eq '^[0-9]{1,3}$' && [ "$((10#$1))" -le 360 ]; }

GOT=0; KN=""; DIR=""; SRC=""; TIME="$NOW"
for attempt in 1 2 3; do
  if curl -sf -m 25 -A "$UA" -D /tmp/rg.h -o /tmp/rg.jpg "https://rgyc.com.au/wind/10_beacon.jpg"; then
    LM=$(grep -i '^last-modified:' /tmp/rg.h | cut -d' ' -f2- | tr -d '\r')
    TIME=$(date -u -d "$LM" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo "$NOW")
    KN=$(box 612 151 68 25 0123456789.); DIR=$(box 612 180 52 25 0123456789)
    if okkn "$KN" && okdir "$DIR"; then GOT=1; SRC=boxes; break; fi
    KN=$(bignum); DIR=$(wedge)
    if okkn "$KN" && okdir "$DIR"; then GOT=1; SRC=dial; break; fi
  fi
  echo "beacon attempt $attempt unreadable (kn='$KN' dir='$DIR')" >&2
  sleep 10
done
if [ "$GOT" = 1 ]; then
  jq -n --argjson kn "$KN" --argjson dir "$((10#$DIR))" --arg t "$TIME" --arg src "$SRC" '{ok:true,kn:$kn,dir:$dir,time:$t,source:$src}' > data/rgyc.json
elif [ -s data/rgyc.json ] && jq -e '.ok==true' data/rgyc.json >/dev/null 2>&1; then
  echo "keeping previous good beacon reading"
else
  jq -n --arg t "$NOW" '{ok:false,reason:"unreadable",time:$t}' > data/rgyc.json
fi
cat data/rgyc.json
