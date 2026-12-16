#!/usr/bin/env bash
# Runs on YOUR Mac (the club's server blocks GitHub's servers but not home connections).
# Every 15 minutes: download the beacon screenshot and publish it to the orphan branch
# "beacon-image" (a single commit that is amended, so the repo does not grow).
# The GitHub Action then reads that copy when it cannot reach the club directly.
# Stops by itself if the club's server starts answering with a CAPTCHA page instead of an image.
set -u
DIR="${1:-$HOME/.corio-beacon}"
URL="https://rgyc.com.au/wind/10_beacon.jpg"
if [ ! -d "$DIR/.git" ]; then
  git clone -q --no-checkout https://github.com/joshua-tas/corio-bay-wind.git "$DIR" || exit 1
  cd "$DIR" && git checkout -q --orphan beacon-image && git rm -rqf . 2>/dev/null
fi
cd "$DIR" || exit 1
git config user.name "beacon-bot"; git config user.email "beacon-bot@users.noreply.github.com"
while true; do
  if curl -sf -m 30 -D /tmp/beacon.h -o beacon.jpg "$URL" && [ "$(head -c2 beacon.jpg | od -An -tx1 | tr -d ' \n')" = ffd8 ]; then
    grep -i '^last-modified:' /tmp/beacon.h | cut -d' ' -f2- | tr -d '\r' > beacon.txt
    git add beacon.jpg beacon.txt
    git commit -q --amend -m "beacon image $(date -u +%FT%TZ)" 2>/dev/null || git commit -q -m "beacon image"
    git push -q --force origin beacon-image && echo "$(date) pushed $(cat beacon.txt)" || echo "$(date) push failed"
  else
    echo "$(date) club server did not return an image (blocked or offline) - stopping"; exit 2
  fi
  sleep 900
done
