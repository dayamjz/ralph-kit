#!/bin/bash
set -uo pipefail

TRACK="${1:?Usage: auto-ralph.sh <track-name> <prd-path> [max-iter-per-cycle]}"
PRD="${2:?Usage: auto-ralph.sh <track-name> <prd-path> [max-iter-per-cycle]}"
MAX_ITER="${3:-10}"

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
STATE_DIR=".ralph-${TRACK}"
LOG_FILE="${STATE_DIR}/auto-ralph.log"

cd "$ROOT_DIR"
mkdir -p "$STATE_DIR"

log() {
    local msg="[$(date '+%Y-%m-%d %H:%M:%S')] [$TRACK] $1"
    echo "$msg"
    echo "$msg" >> "$LOG_FILE"
}

remaining_stories() {
    python3 -c "
import json, sys
with open('$PRD') as f:
    data = json.load(f)
stories = data.get('stories', [])
remaining = sum(1 for s in stories if isinstance(s, dict) and s.get('status','').lower() != 'done')
print(remaining)
" 2>/dev/null || echo "?"
}

max_remaining_budget() {
    python3 -c "
import json, sys

BUDGET_VAL = {'low': 0.25, 'medium': 0.50, 'high': 1.00}

with open('$PRD') as f:
    data = json.load(f)

remaining = [s for s in data.get('stories', []) if s.get('status','').lower() != 'done']
if not remaining:
    print('0.50')
    sys.exit(0)

max_budget = max(BUDGET_VAL.get(s.get('complexity', 'medium'), 0.50) for s in remaining)
print(f'{max_budget:.2f}')
" 2>/dev/null || echo "0.50"
}

parse_reset_time() {
    local msg="$1"
    python3 -c "
import re, sys
from datetime import datetime, timedelta
try:
    import zoneinfo
    tz = zoneinfo.ZoneInfo('America/Los_Angeles')
except:
    import pytz
    tz = pytz.timezone('America/Los_Angeles')

msg = '''$msg'''
match = re.search(r'resets\s+(\d{1,2})(am|pm)', msg, re.IGNORECASE)
if not match:
    print('-1')
    sys.exit(0)

hour = int(match.group(1))
ampm = match.group(2).lower()
if ampm == 'pm' and hour != 12:
    hour += 12
elif ampm == 'am' and hour == 12:
    hour = 0

now = datetime.now(tz)
reset = now.replace(hour=hour, minute=1, second=0, microsecond=0)
if reset <= now:
    reset += timedelta(days=1)

sleep_seconds = int((reset - now).total_seconds())
if sleep_seconds < 60:
    sleep_seconds = 60
print(sleep_seconds)
" 2>/dev/null || echo "-1"
}

CYCLE=0

while true; do
    CYCLE=$((CYCLE + 1))
    REMAINING=$(remaining_stories)

    if [ "$REMAINING" = "0" ]; then
        log "ALL STORIES DONE. Exiting."
        exit 0
    fi

    BUDGET=$(max_remaining_budget)
    log "=== Cycle $CYCLE: $REMAINING stories remaining, budget=\$$BUDGET ==="

    # Clean up dirty files from previous failed/killed iterations
    DIRTY=$(git status --porcelain 2>/dev/null | wc -l | tr -d ' ')
    if [ "$DIRTY" -gt 0 ]; then
        log "Cleaning $DIRTY dirty files from previous cycle"
        git checkout -- . 2>/dev/null
        git clean -fd --exclude='.ralph*' --exclude='node_modules' 2>/dev/null
    fi

    # Reset any stories stuck in_progress (from killed iterations)
    python3 -c "
import json
with open('$PRD') as f:
    data = json.load(f)
changed = False
for s in data.get('stories', []):
    if s.get('status') == 'in_progress':
        s['status'] = 'open'
        s.pop('startedAt', None)
        s.pop('completedAt', None)
        changed = True
if changed:
    with open('$PRD', 'w') as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write('\n')
" 2>/dev/null

    export AGENT_CMD="$HOME/.local/bin/claude -p --dangerously-skip-permissions --model sonnet --effort medium --max-budget-usd $BUDGET --no-session-persistence \"\$(cat {prompt})\""

    RALPH_OUTPUT_FILE="${STATE_DIR}/cycle-${CYCLE}-output.txt"

    PROGRESS_PATH="${STATE_DIR}/progress.md" \
    GUARDRAILS_PATH="${STATE_DIR}/guardrails.md" \
    ERRORS_LOG_PATH="${STATE_DIR}/errors.log" \
    ACTIVITY_LOG_PATH="${STATE_DIR}/activity.log" \
    TMP_DIR="${STATE_DIR}/.tmp" \
    RUNS_DIR="${STATE_DIR}/runs" \
    npx ralph build "$MAX_ITER" --prd "$PRD" 2>&1 | tee "$RALPH_OUTPUT_FILE"

    RALPH_EXIT=$?
    REMAINING=$(remaining_stories)

    if [ "$REMAINING" = "0" ]; then
        log "ALL STORIES DONE after cycle $CYCLE. Exiting."
        exit 0
    fi

    if grep -q "You've hit your limit" "$RALPH_OUTPUT_FILE" 2>/dev/null; then
        LIMIT_MSG=$(grep "You've hit your limit" "$RALPH_OUTPUT_FILE" | tail -1)
        SLEEP_SECS=$(parse_reset_time "$LIMIT_MSG")

        if [ "$SLEEP_SECS" -gt 0 ] 2>/dev/null; then
            WAKE_TIME=$(date -v+"${SLEEP_SECS}S" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || date -d "+${SLEEP_SECS} seconds" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo "in ${SLEEP_SECS}s")
            log "RATE LIMITED. Sleeping ${SLEEP_SECS}s until ~${WAKE_TIME}"
            sleep "$SLEEP_SECS"
            log "Woke up. Restarting."
        else
            log "RATE LIMITED but couldn't parse reset time. Sleeping 2 hours as fallback."
            sleep 7200
            log "Woke up from fallback sleep. Restarting."
        fi
    elif [ "$RALPH_EXIT" -ne 0 ]; then
        log "Ralph exited with code $RALPH_EXIT. Retrying in 30s."
        sleep 30
    else
        log "Cycle $CYCLE complete. $REMAINING stories remain. Restarting."
        sleep 5
    fi
done
