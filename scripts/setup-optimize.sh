#!/bin/bash

# Setup the token optimization loop
# Usage: setup-optimize.sh [OPTIONS]
#   --reference-project PATH   Extract coding standards from this project
#   --max-iterations N         Max iterations (default: 15)
#   --model MODEL              Model for pipeline runs (default: claude-sonnet-4-20250514)
#   -h, --help                 Show help

set -euo pipefail

PLUGIN_ROOT="${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
MAX_ITERATIONS=15
MODEL="claude-sonnet-4-20250514"
REFERENCE_PROJECT=""

while [[ $# -gt 0 ]]; do
  case $1 in
    -h|--help)
      cat << 'HELP_EOF'
Token Optimizer - Skill Pipeline Optimization Loop

USAGE:
  /optimize [OPTIONS]

OPTIONS:
  --reference-project PATH   Extract coding standards from a reference project
  --max-iterations N         Maximum iterations (default: 15)
  --model MODEL              Model for pipeline measurement runs (default: claude-sonnet-4-20250514)
  -h, --help                 Show this help

DESCRIPTION:
  Starts a Ralph-style optimization loop that iteratively improves three skill
  files (architect.md, developer.md, evaluator.md) to minimize token usage
  while maintaining output quality.

  Each iteration:
  1. Runs the 3-step pipeline (architect → developer → evaluator)
  2. Measures token usage per step
  3. Reads evaluator feedback
  4. Rewrites skills to be more token-efficient
  5. Archives skill versions for comparison

PREREQUISITES:
  - skills/architect.md, developer.md, evaluator.md must exist
  - config/project-prompt.txt must exist (the project to generate)
  - config/standards.md should exist (or use --reference-project to generate it)

EXAMPLES:
  /optimize --max-iterations 10
  /optimize --reference-project ~/my-project --max-iterations 20
  /optimize --model claude-sonnet-4-20250514

MONITORING:
  grep '^iteration:' .claude/ralph-loop.local.md
  cat state/results.json | jq '.iterations[-1]'
HELP_EOF
      exit 0
      ;;
    --reference-project)
      REFERENCE_PROJECT="$2"
      shift 2
      ;;
    --max-iterations)
      if [[ ! "$2" =~ ^[0-9]+$ ]]; then
        echo "Error: --max-iterations must be a positive integer, got: $2" >&2
        exit 1
      fi
      MAX_ITERATIONS="$2"
      shift 2
      ;;
    --model)
      MODEL="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Use --help for usage information" >&2
      exit 1
      ;;
  esac
done

# Validate prerequisites
ERRORS=()

if [[ ! -f "skills/architect.md" ]]; then
  ERRORS+=("skills/architect.md not found")
fi
if [[ ! -f "skills/developer.md" ]]; then
  ERRORS+=("skills/developer.md not found")
fi
if [[ ! -f "skills/evaluator.md" ]]; then
  ERRORS+=("skills/evaluator.md not found")
fi
if [[ ! -f "config/project-prompt.txt" ]]; then
  ERRORS+=("config/project-prompt.txt not found — create it with your project description")
fi

if [[ ${#ERRORS[@]} -gt 0 ]]; then
  echo "Error: Missing required files:" >&2
  for err in "${ERRORS[@]}"; do
    echo "  - $err" >&2
  done
  exit 1
fi

# Extract standards from reference project if specified
if [[ -n "$REFERENCE_PROJECT" ]]; then
  echo "Extracting coding standards from: $REFERENCE_PROJECT"
  bash "$PLUGIN_ROOT/scripts/extract-standards.sh" "$REFERENCE_PROJECT" "config/standards.md" --model "$MODEL"
  echo ""
fi

# Check standards exist
if [[ ! -f "config/standards.md" ]]; then
  echo "Warning: config/standards.md not found. Evaluator will use general best practices." >&2
  echo "Use --reference-project to auto-generate standards from an existing project." >&2
  echo "" >&2
  # Create minimal placeholder
  echo "Evaluate against general software engineering best practices." > "config/standards.md"
fi

# Create state directories
mkdir -p state/skill-versions/iteration-001
mkdir -p state/pipeline-output
mkdir -p state/measurements
mkdir -p .claude

# Archive initial skill versions
cp skills/architect.md state/skill-versions/iteration-001/architect.md
cp skills/developer.md state/skill-versions/iteration-001/developer.md
cp skills/evaluator.md state/skill-versions/iteration-001/evaluator.md

# Initialize results log
cat > state/results.json << 'JSON_EOF'
{
  "iterations": [],
  "best": {
    "iteration": 0,
    "total_tokens": null,
    "evaluator_score": null
  },
  "config": {
    "model": null,
    "max_iterations": null,
    "started_at": null
  }
}
JSON_EOF

# Update config in results
STARTED_AT=$(date -u +%Y-%m-%dT%H:%M:%SZ)
TMP_RESULTS=$(mktemp)
jq --arg model "$MODEL" \
   --argjson max "$MAX_ITERATIONS" \
   --arg started "$STARTED_AT" \
   '.config.model = $model | .config.max_iterations = $max | .config.started_at = $started' \
   state/results.json > "$TMP_RESULTS"
mv "$TMP_RESULTS" state/results.json

# Resolve absolute paths for the meta-prompt
ABS_PLUGIN_ROOT=$(cd "$PLUGIN_ROOT" && pwd)
ABS_PROJECT_ROOT=$(pwd)

# Build the meta-prompt
META_PROMPT='You are a token optimization agent. Your goal: minimize the total token usage of the 3-skill pipeline (architect.md, developer.md, evaluator.md) while keeping the evaluator score >= 75.

## Your Process

### Step 1: Run the pipeline measurement

Run this command to test the current skills:

```bash
bash "'"$ABS_PLUGIN_ROOT"'/scripts/measure-pipeline.sh" "'"$ABS_PROJECT_ROOT"'/skills" "'"$ABS_PROJECT_ROOT"'/config" "'"$ABS_PROJECT_ROOT"'/state" --model '"$MODEL"'
```

Read the JSON output. It contains per-step token counts, evaluator score, and efficiency hints.

### Step 2: Read previous results

Read `state/results.json` to see the history of all iterations. Compare current tokens and score to previous.

### Step 3: Read evaluator feedback

Read `state/pipeline-output/evaluator-output.json` for detailed feedback and token efficiency hints.

### Step 4: Update results log

Read `state/results.json`, then use the Edit tool to append the current iteration data to the `iterations` array. Include:
- iteration number
- per-step token counts (architect, developer, evaluator)
- total_tokens
- evaluator_score
- changes_made (brief description of what you changed this iteration)

Update `best` if this iteration has fewer total_tokens AND evaluator_score >= 75.

### Step 5: Decide whether to continue or stop

**STOP and output <promise>OPTIMIZED</promise> if ANY of these are true:**
- Evaluator score >= 75 AND total tokens have not improved for 3 consecutive iterations
- Evaluator score dropped below 50 for 3 consecutive iterations (quality degraded too much)
- This is the first iteration with score >= 75 and tokens seem already minimal

If stopping: restore the best skill versions from `state/skill-versions/iteration-NNN/` back to `skills/`.

### Step 6: Optimize the skill files

If continuing, rewrite the skill files in `skills/` to use fewer tokens. Strategies:

1. **Remove redundant instructions** — delete anything the model would do anyway
2. **Compress language** — shorter phrasing, fewer filler words
3. **Remove examples** — if output format is clear without them
4. **Merge sections** — combine related instructions
5. **Use implicit knowledge** — do not explain things the model already knows
6. **Focus on the expensive step** — look at per-step token counts, optimize the most expensive skill first
7. **Use evaluator hints** — the evaluator provides token_efficiency_hints, apply them

**Important**: Do not change the OUTPUT FORMAT of any skill — the pipeline depends on architect output being parseable by developer, and developer output being parseable by evaluator.

### Step 7: Archive new skill versions

```bash
mkdir -p "state/skill-versions/iteration-NNN"
cp skills/architect.md "state/skill-versions/iteration-NNN/"
cp skills/developer.md "state/skill-versions/iteration-NNN/"
cp skills/evaluator.md "state/skill-versions/iteration-NNN/"
```

Replace NNN with the current iteration number (zero-padded to 3 digits).

### Step 8: Report

Print a summary like this:

```
== Iteration N ==
Architect:  input=X output=Y (skill: Z bytes)
Developer:  input=X output=Y (skill: Z bytes)
Evaluator:  input=X output=Y (skill: Z bytes)
Total: T tokens | Cost: $C
Evaluator score: S/100
Delta: D tokens (P%) from previous
Best so far: iteration B with T tokens @ score S
Strategy: what you changed
```'

# Write the ralph-loop state file
cat > .claude/ralph-loop.local.md <<EOF
---
active: true
iteration: 1
session_id: ${CLAUDE_CODE_SESSION_ID:-}
max_iterations: $MAX_ITERATIONS
completion_promise: "OPTIMIZED"
started_at: "$STARTED_AT"
---

$META_PROMPT
EOF

# Output setup message
cat <<EOF
Token optimization loop activated!

Iteration: 1
Max iterations: $MAX_ITERATIONS
Model: $MODEL
Completion promise: OPTIMIZED

Skills to optimize:
  - skills/architect.md ($(wc -c < skills/architect.md | tr -d ' ') bytes)
  - skills/developer.md ($(wc -c < skills/developer.md | tr -d ' ') bytes)
  - skills/evaluator.md ($(wc -c < skills/evaluator.md | tr -d ' ') bytes)

Project prompt: config/project-prompt.txt
Standards: config/standards.md

The loop will now run the pipeline, measure tokens, and iteratively
compress the skill files until convergence.

To monitor: cat state/results.json | jq '.iterations[-1]'
To cancel: /cancel-optimize
EOF
