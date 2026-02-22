# Ralph config overrides.
# All paths are relative to repo root unless absolute.
# Uncomment and edit as needed.

# PRD_PATH removed — use --prd CLI flag to specify per-track PRD
# PRD_PATH=".agents/tasks/prd.json"
# PROGRESS_PATH=".ralph/progress.md"
# GUARDRAILS_PATH=".ralph/guardrails.md"
# ERRORS_LOG_PATH=".ralph/errors.log"
# ACTIVITY_LOG_PATH=".ralph/activity.log"
# TMP_DIR=".ralph/.tmp"
# RUNS_DIR=".ralph/runs"
# GUARDRAILS_REF=".agents/ralph/references/GUARDRAILS.md"
# CONTEXT_REF=".agents/ralph/references/CONTEXT_ENGINEERING.md"
# ACTIVITY_CMD=".agents/ralph/log-activity.sh"
# AGENT_CMD defaults are defined in agents.sh. Override here if needed.
# auto-ralph.sh exports AGENT_CMD with a per-story budget; fall back to default.
if [ -z "${AGENT_CMD:-}" ]; then
    AGENT_CMD="__CLAUDE_PATH__ -p --dangerously-skip-permissions --model sonnet --effort medium --max-budget-usd __BUDGET__ --no-session-persistence \"\$(cat {prompt})\""
fi
PRD_AGENT_CMD="__CLAUDE_PATH__ --dangerously-skip-permissions {prompt}"
# AGENTS_PATH="AGENTS.md"
# PROMPT_BUILD=".agents/ralph/PROMPT_build.md"
# NO_COMMIT=false
# MAX_ITERATIONS=25
# Auto-reopen stories stuck in_progress for >N seconds (safety net for killed loops)
STALE_SECONDS=__STALE_SECONDS__
