#!/bin/bash

# Extract coding standards from a reference project using Claude
# Usage: extract-standards.sh <reference-project-path> <output-path> [--model MODEL]

set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "Usage: extract-standards.sh <reference-project-path> <output-path> [--model MODEL]" >&2
  exit 1
fi

REF_PROJECT="$1"
OUTPUT_PATH="$2"
MODEL="claude-sonnet-4-20250514"

shift 2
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

if [[ ! -d "$REF_PROJECT" ]]; then
  echo "Error: Reference project directory not found: $REF_PROJECT" >&2
  exit 1
fi

# Collect project files for analysis (skip node_modules, .git, binaries, etc.)
# Limit to common source files, cap at 50 files to stay within token limits
FILE_LIST=$(find "$REF_PROJECT" \
  -type f \
  \( -name "*.ts" -o -name "*.tsx" -o -name "*.js" -o -name "*.jsx" \
     -o -name "*.py" -o -name "*.go" -o -name "*.rs" \
     -o -name "*.css" -o -name "*.scss" \
     -o -name "*.json" -o -name "*.yaml" -o -name "*.yml" \
     -o -name "*.toml" -o -name "*.md" \) \
  ! -path "*/node_modules/*" \
  ! -path "*/.git/*" \
  ! -path "*/dist/*" \
  ! -path "*/build/*" \
  ! -path "*/.next/*" \
  ! -path "*/vendor/*" \
  ! -path "*/__pycache__/*" \
  | head -50)

if [[ -z "$FILE_LIST" ]]; then
  echo "Error: No source files found in $REF_PROJECT" >&2
  exit 1
fi

# Build a combined view of the project files
PROJECT_CONTENT=""
while IFS= read -r file; do
  REL_PATH="${file#$REF_PROJECT/}"
  CONTENT=$(head -100 "$file" 2>/dev/null || true)
  if [[ -n "$CONTENT" ]]; then
    PROJECT_CONTENT+="
--- $REL_PATH ---
$CONTENT
"
  fi
done <<< "$FILE_LIST"

# Also grab tree structure
TREE_STRUCTURE=$(find "$REF_PROJECT" \
  -type f \
  ! -path "*/node_modules/*" \
  ! -path "*/.git/*" \
  ! -path "*/dist/*" \
  ! -path "*/build/*" \
  ! -path "*/.next/*" \
  ! -path "*/vendor/*" \
  ! -path "*/__pycache__/*" \
  | sed "s|$REF_PROJECT/||" \
  | sort \
  | head -100)

PROMPT="Analyze this project and extract its coding standards into a concise document.

## Project Structure
$TREE_STRUCTURE

## Source Files (first 100 lines each)
$PROJECT_CONTENT

## Instructions
Produce a markdown document titled 'Coding Standards' that captures:

1. **Naming Conventions** — variables, functions, files, directories, components
2. **File Organization** — folder structure patterns, what goes where
3. **Code Style** — formatting, import ordering, export patterns
4. **Error Handling** — how errors are handled, patterns used
5. **Architecture Patterns** — state management, data flow, API patterns, component patterns
6. **Type System** — how types/interfaces are used, naming, organization
7. **Testing** — test file naming, patterns, what gets tested

Be specific and reference actual examples from the code. Keep it concise — this document will be used as a system prompt, so every token counts. No fluff, just the standards."

# Run Claude to analyze
RESULT=$(claude -p \
  --output-format text \
  --model "$MODEL" \
  "$PROMPT" 2>/dev/null)

# Write standards to output
echo "$RESULT" > "$OUTPUT_PATH"

echo "Standards extracted to: $OUTPUT_PATH"
echo "Size: $(wc -c < "$OUTPUT_PATH") bytes"
