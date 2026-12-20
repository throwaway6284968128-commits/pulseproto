#!/usr/bin/env bash
# Usage: report.sh LOGFILE TITLE
# Copies the smoke test's "SMOKE|" lines (and, on failure, the end of the log)
# into the job summary and into annotations, which show on the run page.
log="$1"; title="$2"
[ -f "$log" ] || { echo "::warning title=$title::no log file (the test did not start)"; exit 0; }
enc() { sed -e 's/%/%25/g' -e 's/\r/%0D/g' | awk 'BEGIN{ORS="%0A"} {print}'; }
smoke=$(grep -o 'SMOKE|.*' "$log" | sed 's/^SMOKE|//')
{
  echo "### $title"
  echo '```'
  if [ -n "$smoke" ]; then echo "$smoke"; else echo "(no SMOKE lines)"; fi
  echo '```'
} >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
echo "::notice title=$title::$(printf '%s\n' "${smoke:-no SMOKE lines}" | enc)"
if grep -qE 'Some tests failed|\[E\]|EXCEPTION CAUGHT|Error:|FAILURE' "$log"; then
  echo "::error title=$title (log tail)::$(tail -n 80 "$log" | cut -c1-300 | enc)"
fi
