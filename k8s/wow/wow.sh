#!/bin/sh
set -eu
MODE="${1:-nudge}"
case "$MODE" in
  weekly) HEADER="WoW weekly wrap-up (reset is about 1 hour away)" ;;
  *)      HEADER="WoW mid-week check" ;;
esac

OUT=""
for ENTRY in $CHARS; do
  NAME="${ENTRY%%:*}"
  REALM="${ENTRY#*:}"
  if ! J=$(curl -fsS -m 20 "https://raider.io/api/v1/characters/profile?region=${REGION}&realm=${REALM}&name=${NAME}&fields=mythic_plus_weekly_highest_level_runs,mythic_plus_scores_by_season:current"); then
    OUT=$(printf '%s\n%s' "$OUT" "${NAME}: lookup failed")
    continue
  fi
  LINE=$(echo "$J" | jq -r '
    (.mythic_plus_weekly_highest_level_runs // [] | map(.mythic_level) | sort | reverse) as $l
    | "\(.name): score \(.mythic_plus_scores_by_season[0].scores.all // 0), \($l | length) runs | vault: "
      + ([0,3,7] | map(if $l[.] then "+\($l[.])" else "-" end) | join(" / "))')
  OUT=$(printf '%s\n%s' "$OUT" "$LINE")
done

MSG=$(printf '**%s**%s' "$HEADER" "$OUT")
jq -n --arg c "$MSG" '{content:$c}' | curl -fsS -m 10 -H "Content-Type: application/json" -d @- "$URL"