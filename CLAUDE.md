# Token Usage Research

This project is a Claude Code plugin that iteratively optimizes a 3-skill pipeline for minimal token usage.

## How it works

Three skill files form a pipeline: `architect.md` → `developer.md` → `evaluator.md`. The optimizer runs this pipeline, measures token usage per step, and uses evaluator feedback to compress the skills while maintaining output quality.

## Commands

- `/optimize` — Start the optimization loop
- `/cancel-optimize` — Cancel an active loop

## Key directories

- `skills/` — The 3 skill files being optimized
- `config/` — Project prompt and coding standards
- `state/` — Runtime data (gitignored): results, skill versions, pipeline output
- `scripts/` — Shell scripts for measurement and setup
- `hooks/` — Ralph-loop stop hook (prevents exit, re-feeds prompt)

## Running the optimizer

```bash
# Basic run (15 iterations max)
/optimize

# With reference project for standards extraction
/optimize --reference-project ~/my-project --max-iterations 20

# With specific model
/optimize --model claude-sonnet-4-20250514
```

## Results

After optimization, check `state/results.json` for per-iteration metrics. The best skill versions are restored to `skills/` automatically. All versions are archived in `state/skill-versions/`.
