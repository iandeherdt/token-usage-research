#!/bin/bash

# Run the 3-step skill pipeline and measure token usage per step
# Usage: measure-pipeline.sh <skills-dir> <config-dir> <state-dir> [--model MODEL]

set -euo pipefail

SKILLS_DIR="$1"
CONFIG_DIR="$2"
STATE_DIR="$3"
MODEL="claude-sonnet-4-20250514"

shift 3
while [[ $# -gt 0 ]]; do
  case $1 in
    --model)
      MODEL="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

# Ensure output directories exist
mkdir -p "$STATE_DIR/pipeline-output"
mkdir -p "$STATE_DIR/measurements"

# Read project prompt
PROJECT_PROMPT=$(cat "$CONFIG_DIR/project-prompt.txt")

# Read standards (if exists)
STANDARDS=""
if [[ -f "$CONFIG_DIR/standards.md" ]]; then
  STANDARDS=$(cat "$CONFIG_DIR/standards.md")
fi

echo "=== Pipeline Measurement ===" >&2
echo "Model: $MODEL" >&2
echo "" >&2

# ============================================================
# Step 1: Architect
# ============================================================
echo "Step 1/3: Running architect..." >&2

A_RESULT=$(claude -p \
  --output-format json \
  --system-prompt "$(cat "$SKILLS_DIR/architect.md")" \
  --model "$MODEL" \
  "$PROJECT_PROMPT" 2>/dev/null)

# Save raw measurement
echo "$A_RESULT" > "$STATE_DIR/measurements/architect.json"

# Extract architect output text
A_OUTPUT=$(echo "$A_RESULT" | jq -r '.result // empty')
echo "$A_OUTPUT" > "$STATE_DIR/pipeline-output/architect-output.md"

# Extract token counts
A_INPUT=$(echo "$A_RESULT" | jq -r '.input_tokens // 0')
A_OUTPUT_TOKENS=$(echo "$A_RESULT" | jq -r '.output_tokens // 0')
A_COST=$(echo "$A_RESULT" | jq -r '.cost_usd // 0')

echo "  Architect: input=$A_INPUT output=$A_OUTPUT_TOKENS cost=\$$A_COST" >&2

# ============================================================
# Step 2: Developer
# ============================================================
echo "Step 2/3: Running developer..." >&2

D_RESULT=$(claude -p \
  --output-format json \
  --system-prompt "$(cat "$SKILLS_DIR/developer.md")" \
  --model "$MODEL" \
  "$A_OUTPUT" 2>/dev/null)

# Save raw measurement
echo "$D_RESULT" > "$STATE_DIR/measurements/developer.json"

# Extract developer output text
D_OUTPUT=$(echo "$D_RESULT" | jq -r '.result // empty')
echo "$D_OUTPUT" > "$STATE_DIR/pipeline-output/developer-output.txt"

# Extract token counts
D_INPUT=$(echo "$D_RESULT" | jq -r '.input_tokens // 0')
D_OUTPUT_TOKENS=$(echo "$D_RESULT" | jq -r '.output_tokens // 0')
D_COST=$(echo "$D_RESULT" | jq -r '.cost_usd // 0')

echo "  Developer: input=$D_INPUT output=$D_OUTPUT_TOKENS cost=\$$D_COST" >&2

# ============================================================
# Step 3: Evaluator
# ============================================================
echo "Step 3/3: Running evaluator..." >&2

# Build evaluator input: code + standards
EVAL_INPUT="## Coding Standards
$STANDARDS

## Generated Code
$D_OUTPUT"

E_RESULT=$(claude -p \
  --output-format json \
  --system-prompt "$(cat "$SKILLS_DIR/evaluator.md")" \
  --model "$MODEL" \
  "$EVAL_INPUT" 2>/dev/null)

# Save raw measurement
echo "$E_RESULT" > "$STATE_DIR/measurements/evaluator.json"

# Extract evaluator output
E_OUTPUT=$(echo "$E_RESULT" | jq -r '.result // empty')
echo "$E_OUTPUT" > "$STATE_DIR/pipeline-output/evaluator-output.json"

# Extract token counts
E_INPUT=$(echo "$E_RESULT" | jq -r '.input_tokens // 0')
E_OUTPUT_TOKENS=$(echo "$E_RESULT" | jq -r '.output_tokens // 0')
E_COST=$(echo "$E_RESULT" | jq -r '.cost_usd // 0')

echo "  Evaluator: input=$E_INPUT output=$E_OUTPUT_TOKENS cost=\$$E_COST" >&2

# ============================================================
# Parse evaluator score
# ============================================================
# Try to extract score from evaluator JSON output
EVAL_SCORE=$(echo "$E_OUTPUT" | jq -r '.score // -1' 2>/dev/null || echo "-1")
EVAL_SUMMARY=$(echo "$E_OUTPUT" | jq -r '.summary // "Failed to parse evaluator output"' 2>/dev/null || echo "Failed to parse evaluator output")
EVAL_HINTS=$(echo "$E_OUTPUT" | jq -r '.token_efficiency_hints // []' 2>/dev/null || echo "[]")

# ============================================================
# Calculate totals and output final measurement
# ============================================================
TOTAL_INPUT=$((A_INPUT + D_INPUT + E_INPUT))
TOTAL_OUTPUT=$((A_OUTPUT_TOKENS + D_OUTPUT_TOKENS + E_OUTPUT_TOKENS))
TOTAL_TOKENS=$((TOTAL_INPUT + TOTAL_OUTPUT))

# Get skill file sizes
A_SIZE=$(wc -c < "$SKILLS_DIR/architect.md" | tr -d ' ')
D_SIZE=$(wc -c < "$SKILLS_DIR/developer.md" | tr -d ' ')
E_SIZE=$(wc -c < "$SKILLS_DIR/evaluator.md" | tr -d ' ')
TOTAL_SKILL_SIZE=$((A_SIZE + D_SIZE + E_SIZE))

# Output final JSON summary to stdout
cat <<EOF
{
  "architect": {
    "input_tokens": $A_INPUT,
    "output_tokens": $A_OUTPUT_TOKENS,
    "cost_usd": $A_COST,
    "skill_size_bytes": $A_SIZE
  },
  "developer": {
    "input_tokens": $D_INPUT,
    "output_tokens": $D_OUTPUT_TOKENS,
    "cost_usd": $D_COST,
    "skill_size_bytes": $D_SIZE
  },
  "evaluator": {
    "input_tokens": $E_INPUT,
    "output_tokens": $E_OUTPUT_TOKENS,
    "cost_usd": $E_COST,
    "skill_size_bytes": $E_SIZE
  },
  "totals": {
    "input_tokens": $TOTAL_INPUT,
    "output_tokens": $TOTAL_OUTPUT,
    "total_tokens": $TOTAL_TOKENS,
    "total_skill_size_bytes": $TOTAL_SKILL_SIZE
  },
  "evaluator_score": $EVAL_SCORE,
  "evaluator_summary": $(echo "$EVAL_SUMMARY" | jq -Rs .),
  "evaluator_hints": $EVAL_HINTS
}
EOF

echo "" >&2
echo "=== Pipeline Complete ===" >&2
echo "Total tokens: $TOTAL_TOKENS (input: $TOTAL_INPUT, output: $TOTAL_OUTPUT)" >&2
echo "Evaluator score: $EVAL_SCORE/100" >&2
echo "Total skill size: $TOTAL_SKILL_SIZE bytes" >&2
