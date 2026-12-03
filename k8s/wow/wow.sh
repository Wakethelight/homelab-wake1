#!/bin/sh
set -eu
MODE="${1:-nudge}"
case "$MODE" in
  weekly) HEADER="**WoW weekly wrap-up** (reset is about 1 hour away)" ;;
  *)      HEADER="**WoW mid-week check**" ;;
esac

NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
EMBEDS="[]"
for ENTRY in $CHARS; do
  NAME="${ENTRY%%:*}"
  REALM="${ENTRY#*:}"
  if ! J=$(curl -fsS -m 20 "https://raider.io/api/v1/characters/profile?region=${REGION}&realm=${REALM}&name=${NAME}&fields=mythic_plus_weekly_highest_level_runs,mythic_plus_scores_by_season:current"); then
    E=$(jq -nc --arg n "$NAME" '{title: ($n + ": lookup failed"), color: 15548997}')
  else
    E=$(echo "$J" | jq -c --arg now "$NOW" '
      (.mythic_plus_weekly_highest_level_runs // [] | map(.mythic_level) | sort | reverse) as $l
      | ([0,3,7] | map(if $l[.] then "✅ +\($l[.])" else "⬜" end)) as $v
      | ([0,3,7] | map(select($l[.] != null)) | length) as $open
      | {
          title: "\(.name) · \(.active_spec_name) \(.class)",
          url: .profile_url,
          color: (if $open == 3 then 5763719 elif $open > 0 then 16705372 else 9807270 end),
          fields: [
            {name: "Score", value: "\(.mythic_plus_scores_by_season[0].scores.all // 0)", inline: true},
            {name: "Runs this week", value: "\($l | length)", inline: true},
            {name: "Vault", value: ($v | join("  ")), inline: true}
          ],
          footer: {text: "Raider.IO · \(.realm)"},
          timestamp: $now
        } + (if .thumbnail_url then {thumbnail: {url: .thumbnail_url}} else {} end)')
  fi
  EMBEDS=$(echo "$EMBEDS" | jq -c --argjson e "$E" '. + [$e]')
done

PAYLOAD=$(jq -nc --arg c "$HEADER" --argjson e "$EMBEDS" '{content: $c, embeds: $e}')
if [ "${DRY:-}" = "1" ]; then
  echo "$PAYLOAD" | jq .
else
  echo "$PAYLOAD" | curl -fsS -m 10 -H "Content-Type: application/json" -d @- "$URL"
fi