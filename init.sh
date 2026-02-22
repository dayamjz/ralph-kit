#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATES="$SCRIPT_DIR/templates"
TARGET="${1:-.}"

if [ ! -d "$TARGET" ]; then
    echo "Error: Target directory '$TARGET' does not exist."
    exit 1
fi

TARGET="$(cd "$TARGET" && pwd)"

echo "╔══════════════════════════════════════╗"
echo "║         Ralph Kit — init.sh          ║"
echo "╚══════════════════════════════════════╝"
echo ""
echo "Target: $TARGET"
echo ""

# ── Interactive prompts ──────────────────────────────────────────────

read -rp "Project name: " PROJECT_NAME
if [ -z "$PROJECT_NAME" ]; then
    echo "Error: Project name is required."
    exit 1
fi

read -rp "Stack (e.g., React + Vite, SwiftUI + SpriteKit): " STACK
STACK="${STACK:-Not specified}"

read -rp "Target platform (e.g., web, iOS simulator, Docker): " PLATFORM
PLATFORM="${PLATFORM:-Not specified}"

echo ""
echo "Agent CLI for headless loop:"
echo "  1) claude (default)"
echo "  2) codex"
echo "  3) droid"
echo "  4) opencode"
read -rp "Choice [1]: " AGENT_CHOICE
case "${AGENT_CHOICE:-1}" in
    2) AGENT="codex" ;;
    3) AGENT="droid" ;;
    4) AGENT="opencode" ;;
    *) AGENT="claude" ;;
esac

read -rp "Default budget per story in USD [0.50]: " BUDGET
BUDGET="${BUDGET:-0.50}"

read -rp "Stale story timeout in seconds [1200]: " STALE
STALE="${STALE:-1200}"

read -rp "Quality gate command (e.g., npm run build, cargo test): " QUALITY_GATE
QUALITY_GATE="${QUALITY_GATE:-echo 'No quality gate configured'}"

read -rp "Include dev-browser skill? (y/n) [n]: " INCLUDE_BROWSER
INCLUDE_BROWSER="${INCLUDE_BROWSER:-n}"

if [[ "$INCLUDE_BROWSER" =~ ^[Yy] ]]; then
    BROWSER_TESTING="If the project has a web UI, use the dev-browser skill for browser-based verification."
else
    BROWSER_TESTING="Not applicable for this project — verify via build commands only."
fi

# Resolve claude path
CLAUDE_PATH="$(command -v claude 2>/dev/null || echo '$HOME/.local/bin/claude')"

echo ""
echo "─────────────────────────────────────"
echo "  Project:      $PROJECT_NAME"
echo "  Agent:        $AGENT"
echo "  Budget:       \$$BUDGET/story"
echo "  Quality gate: $QUALITY_GATE"
echo "  Browser:      $INCLUDE_BROWSER"
echo "─────────────────────────────────────"
echo ""
read -rp "Proceed? (Y/n): " CONFIRM
if [[ "${CONFIRM:-Y}" =~ ^[Nn] ]]; then
    echo "Aborted."
    exit 0
fi

echo ""
echo "Scaffolding Ralph infrastructure..."

# ── Copy template files ──────────────────────────────────────────────

# .agents/ralph/ — prompt, agents.sh, log-activity, references
mkdir -p "$TARGET/.agents/ralph/references"
mkdir -p "$TARGET/.agents/tasks"
cp "$TEMPLATES/agents/ralph/PROMPT_build.md" "$TARGET/.agents/ralph/PROMPT_build.md"
cp "$TEMPLATES/agents/ralph/agents.sh"       "$TARGET/.agents/ralph/agents.sh"
cp "$TEMPLATES/agents/ralph/log-activity.sh" "$TARGET/.agents/ralph/log-activity.sh"
chmod +x "$TARGET/.agents/ralph/log-activity.sh"
cp "$TEMPLATES/agents/ralph/references/GUARDRAILS.md"          "$TARGET/.agents/ralph/references/GUARDRAILS.md"
cp "$TEMPLATES/agents/ralph/references/CONTEXT_ENGINEERING.md" "$TARGET/.agents/ralph/references/CONTEXT_ENGINEERING.md"

# config.sh — render from template
sed \
    -e "s|__CLAUDE_PATH__|$CLAUDE_PATH|g" \
    -e "s|__BUDGET__|$BUDGET|g" \
    -e "s|__STALE_SECONDS__|$STALE|g" \
    "$TEMPLATES/agents/ralph/config.sh.tpl" > "$TARGET/.agents/ralph/config.sh"

# Set DEFAULT_AGENT in agents.sh
sed -i.bak "s|^DEFAULT_AGENT=.*|DEFAULT_AGENT=\"$AGENT\"|" "$TARGET/.agents/ralph/agents.sh"
rm -f "$TARGET/.agents/ralph/agents.sh.bak"

# Replace {{BROWSER_TESTING}} in PROMPT_build.md
sed -i.bak "s|{{BROWSER_TESTING}}|$BROWSER_TESTING|g" "$TARGET/.agents/ralph/PROMPT_build.md"
rm -f "$TARGET/.agents/ralph/PROMPT_build.md.bak"

# auto-ralph.sh
cp "$TEMPLATES/auto-ralph.sh" "$TARGET/auto-ralph.sh"
chmod +x "$TARGET/auto-ralph.sh"

# AGENTS.md — render from template
sed \
    -e "s|__PROJECT_NAME__|$PROJECT_NAME|g" \
    -e "s|__STACK__|$STACK|g" \
    -e "s|__TARGET__|$PLATFORM|g" \
    -e "s|__QUALITY_GATE__|$QUALITY_GATE|g" \
    -e "s|__FILE_STRUCTURE__|TODO: Add your project file structure here|g" \
    "$TEMPLATES/AGENTS.md.tpl" > "$TARGET/AGENTS.md"

# Skills
mkdir -p "$TARGET/.claude/skills/prd"
mkdir -p "$TARGET/.claude/skills/commit"
cp "$TEMPLATES/claude/skills/prd/SKILL.md"    "$TARGET/.claude/skills/prd/SKILL.md"
cp "$TEMPLATES/claude/skills/commit/SKILL.md" "$TARGET/.claude/skills/commit/SKILL.md"

if [[ "$INCLUDE_BROWSER" =~ ^[Yy] ]]; then
    cp -R "$TEMPLATES/claude/skills/dev-browser" "$TARGET/.claude/skills/dev-browser"
fi

# Cursor rule
mkdir -p "$TARGET/.cursor/rules"
cp "$TEMPLATES/cursor/rules/ralph-workflow.mdc" "$TARGET/.cursor/rules/ralph-workflow.mdc"

# ── State directory ──────────────────────────────────────────────────

mkdir -p "$TARGET/.ralph"
[ -f "$TARGET/.ralph/progress.md" ]   || echo "# Progress Log" > "$TARGET/.ralph/progress.md"
[ -f "$TARGET/.ralph/guardrails.md" ] || echo "# Guardrails" > "$TARGET/.ralph/guardrails.md"
[ -f "$TARGET/.ralph/errors.log" ]    || touch "$TARGET/.ralph/errors.log"

# ── .gitignore ───────────────────────────────────────────────────────

if [ -f "$TARGET/.gitignore" ]; then
    if ! grep -q '.ralph/' "$TARGET/.gitignore" 2>/dev/null; then
        echo "" >> "$TARGET/.gitignore"
        cat "$TEMPLATES/gitignore-ralph.tpl" >> "$TARGET/.gitignore"
    fi
else
    cp "$TEMPLATES/gitignore-ralph.tpl" "$TARGET/.gitignore"
fi

# ── npm + @iannuttall/ralph ──────────────────────────────────────────

if [ ! -f "$TARGET/package.json" ]; then
    echo "Initializing package.json..."
    (cd "$TARGET" && npm init -y --silent 2>/dev/null)
fi

if ! grep -q '@iannuttall/ralph' "$TARGET/package.json" 2>/dev/null; then
    echo "Installing @iannuttall/ralph..."
    (cd "$TARGET" && npm install @iannuttall/ralph --save 2>/dev/null) || echo "Warning: npm install failed. Run 'npm install @iannuttall/ralph' manually."
fi

# ── Done ─────────────────────────────────────────────────────────────

echo ""
echo "╔══════════════════════════════════════╗"
echo "║            Setup Complete            ║"
echo "╚══════════════════════════════════════╝"
echo ""
echo "Files created:"
echo "  .agents/ralph/        Loop config, prompt, references"
echo "  .agents/tasks/        PRD files go here"
echo "  .claude/skills/       PRD, commit$([ "$INCLUDE_BROWSER" = "y" ] && echo ', dev-browser') skills"
echo "  .cursor/rules/        Ralph workflow rule for Cursor"
echo "  .ralph/               Runtime state (progress, guardrails)"
echo "  auto-ralph.sh         Outer loop for headless runs"
echo "  AGENTS.md             Project build instructions"
echo ""
echo "Quick start:"
echo ""
echo "  1. Generate a PRD (in Cursor):"
echo "     Tell the agent: \"create a prd for [feature] at .agents/tasks/prd-myfeature.json\""
echo ""
echo "  2. Interactive mode (Cursor):"
echo "     Tell the agent: \"implement next story\""
echo "     The ralph-workflow rule will guide the agent through the PRD."
echo ""
echo "  3. Headless mode (terminal):"
echo "     ./auto-ralph.sh main .agents/tasks/prd-myfeature.json"
echo ""
echo "  4. Single iteration (terminal):"
echo "     npx ralph build 1 --prd .agents/tasks/prd-myfeature.json"
echo ""
