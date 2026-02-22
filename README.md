# Ralph Kit

Drop-in autonomous agent infrastructure for any project. Supports both headless Claude CLI loops (overnight runs) and interactive Cursor agent mode (daytime work).

Built on [@iannuttall/ralph](https://github.com/iannuttall/ralph) with battle-tested customizations: multi-track PRDs, auto rate-limit recovery, stale story reset, per-story budgets, guardrails system, and Cursor integration.

## Quick Start

```bash
# Point at any project directory
~/ralph-kit/init.sh /path/to/my-project

# Or run from inside the project
cd my-project && ~/ralph-kit/init.sh
```

The script asks a few questions (project name, agent CLI, budget, quality gate command) and scaffolds everything.

## What Gets Created

```
my-project/
├── .agents/
│   ├── ralph/              # Loop config, build prompt, references
│   │   ├── config.sh       # Agent CLI, budget, stale timeout
│   │   ├── PROMPT_build.md # Injected into each agent iteration
│   │   ├── agents.sh       # Agent command templates
│   │   ├── log-activity.sh
│   │   └── references/
│   │       ├── GUARDRAILS.md
│   │       └── CONTEXT_ENGINEERING.md
│   └── tasks/              # PRD JSON files go here
├── .claude/skills/
│   ├── prd/SKILL.md        # PRD generation skill
│   └── commit/SKILL.md     # Conventional commit skill
├── .cursor/rules/
│   └── ralph-workflow.mdc  # Cursor agent integration
├── .ralph/                 # Runtime state (gitignored)
│   ├── progress.md
│   ├── guardrails.md
│   └── errors.log
├── auto-ralph.sh           # Outer loop for headless runs
└── AGENTS.md               # Project build instructions
```

## Two Modes of Operation

### Mode 1: Interactive (Cursor)

The `.cursor/rules/ralph-workflow.mdc` rule teaches the Cursor agent how to work through PRD stories. Just say:

- "implement next story"
- "ralph build"
- "implement UI-003"

The agent will: find the next open story → read guardrails → implement → verify → commit → update PRD status → log progress.

### Mode 2: Headless (Terminal)

Run the outer loop overnight. It handles rate limits, stale stories, and budget per story:

```bash
# Single track
./auto-ralph.sh main .agents/tasks/prd-myfeature.json

# Parallel tracks (two terminal windows)
./auto-ralph.sh engine .agents/tasks/prd-engine.json
./auto-ralph.sh ui .agents/tasks/prd-ui.json
```

Single iteration for testing:

```bash
npx ralph build 1 --prd .agents/tasks/prd-myfeature.json
```

## Workflow

### 1. Create a PRD

In Cursor, tell the agent:

```
create a prd for [your feature] at .agents/tasks/prd-myfeature.json
```

The PRD skill asks clarifying questions and generates a JSON file with stories, dependencies, and quality gates.

### 2. Implement Stories

**Cursor:** "implement next story" — one story per conversation for clean context.

**Terminal:** `./auto-ralph.sh main .agents/tasks/prd-myfeature.json` — runs until all stories are done.

### 3. Track Progress

- `.ralph/progress.md` — append-only log of every completed story
- `.ralph/guardrails.md` — "signs" that prevent repeat mistakes
- `.ralph/errors.log` — repeated failures for the agent to avoid
- PRD JSON `status` field — `open` → `in_progress` → `done`

## Customization

### config.sh

Override any Ralph defaults:

```bash
STALE_SECONDS=1200          # Reset stuck stories after 20 min
# MAX_ITERATIONS=25         # Max stories per ralph build run
# NO_COMMIT=false           # Dry-run mode
```

### AGENTS.md

Project-specific build instructions, coding conventions, and quality gate commands. Every agent iteration reads this file.

### PROMPT_build.md

The prompt injected into each headless iteration. Edit to add project-specific rules. Uses `{{PLACEHOLDER}}` tokens that the loop fills at runtime.

### Adding Skills

Drop any skill into `.claude/skills/<name>/SKILL.md`. The agent references skills via `$skillname` in prompts.

## How It Works

```
┌──────────────────────────────────────────────────┐
│                  auto-ralph.sh                    │
│  Forever loop: rate limits, budgets, cleanup      │
│                                                   │
│  ┌──────────────────────────────────────────────┐ │
│  │             ralph build (loop.sh)             │ │
│  │  Per iteration:                               │ │
│  │  1. Pick next open story from PRD JSON        │ │
│  │  2. Render PROMPT_build.md with story details │ │
│  │  3. Spawn fresh agent (clean context)         │ │
│  │  4. Agent implements + verifies + commits     │ │
│  │  5. Check for <promise>COMPLETE</promise>     │ │
│  │  6. Mark story done, log progress             │ │
│  │  7. Next iteration                            │ │
│  └──────────────────────────────────────────────┘ │
└──────────────────────────────────────────────────┘

Cursor mode follows the same steps but driven by
the ralph-workflow.mdc rule instead of loop.sh.
```

Key principle: **fresh context per iteration**. Each agent invocation starts clean. Memory lives in files (PRD, progress, guardrails, git), not in the context window.

## Requirements

- Node.js 18+ (for `npx ralph`)
- One of: `claude`, `codex`, `droid`, or `opencode` CLI installed
- Git (for commit tracking and state persistence)
- Cursor (for interactive mode)
