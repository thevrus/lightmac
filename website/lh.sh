#!/usr/bin/env bash
# Speed check: median of 3 Lighthouse runs per form factor, then the mobile audit list.
# Usage: ./lh.sh <url>
set -e
URL=$1
mkdir -p .lh
for f in mobile desktop; do
  for i in 1 2 3; do
    if [ "$f" = desktop ]; then preset=--preset=desktop; else preset=; fi
    npx -y lighthouse@latest "$URL" --only-categories=performance --quiet \
      --chrome-flags='--headless=new' --output=json --output-path=.lh/$f-$i.json \
      $preset
  done
  echo "$f median: $(for i in 1 2 3; do jq '.categories.performance.score*100|round' .lh/$f-$i.json; done | sort -n | sed -n 2p)"
done
echo "--- mobile fixes, biggest first ---"
jq -r '[.audits[] | select(.score!=null and .score<1 and .metricSavings!=null)]
  | sort_by(-(((.metricSavings.LCP//0)+(.metricSavings.FCP//0)+(.metricSavings.TBT//0))))
  | .[] | "\(.id) \(.metricSavings) \(.title)"' .lh/mobile-3.json
