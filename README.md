# Token Usage Research

A Claude Code plugin that iteratively optimizes a 3-skill pipeline for minimal token usage using a [Ralph loop](https://ghuntley.com/ralph/).

## What it does

Three skill files form a sequential pipeline:

```
architect.md → developer.md → evaluator.md
```

1. **Architect** receives a project description, outputs an architecture plan
2. **Developer** receives the plan, outputs complete code files
3. **Evaluator** receives the code + your coding standards, scores quality and gives feedback

The optimizer runs this pipeline in a loop, measures token usage per step, and uses the evaluator's feedback to compress the skills — making them shorter and more efficient while keeping output quality above a threshold (score >= 75/100).

## How it works

The plugin uses the official [ralph-loop](https://github.com/anthropics/claude-code) stop hook pattern:

1. `/optimize` initializes the loop state and starts the first iteration
2. Each iteration runs the 3-step pipeline via `claude -p`, capturing token counts
3. Claude evaluates the results, rewrites the skills to be more concise, and reports metrics
4. The stop hook intercepts the session exit and re-feeds the optimization prompt
5. The loop continues until convergence or max iterations

All skill versions are archived per iteration, so you can compare and roll back.

## Quick start

```bash
# 1. Clone and enter the project
git clone https://github.com/iandeherdt/token-usage-research.git
cd token-usage-research

# 2. Open Claude Code in this directory (the plugin auto-loads)
claude

# 3. Start optimizing (basic run)
/optimize

# 4. Or with a reference project to extract your coding standards
/optimize --reference-project ~/my-project --max-iterations 20

# 5. Or with a specific model for the pipeline runs
/optimize --model claude-sonnet-4-20250514
```

## Commands

| Command | Description |
|---|---|
| `/optimize [OPTIONS]` | Start the optimization loop |
| `/cancel-optimize` | Cancel an active loop |

### `/optimize` options

| Option | Default | Description |
|---|---|---|
| `--max-iterations N` | 15 | Maximum iterations before auto-stop |
| `--reference-project PATH` | — | Extract coding standards from this local project |
| `--model MODEL` | `claude-sonnet-4-20250514` | Model used for pipeline measurement runs |

## Project structure

```
.claude-plugin/plugin.json     Plugin manifest
hooks/
  hooks.json                   Stop hook registration
  stop-hook.sh                 Ralph-loop stop hook (prevents exit, re-feeds prompt)
commands/
  optimize.md                  /optimize slash command
  cancel-optimize.md           /cancel-optimize slash command
scripts/
  setup-optimize.sh            Initializes loop state and config
  measure-pipeline.sh          Runs the 3-step pipeline, measures tokens per step
  extract-standards.sh         Analyzes a reference project → standards.md
skills/
  architect.md                 Skill 1: architecture planning
  developer.md                 Skill 2: code generation
  evaluator.md                 Skill 3: quality evaluation
config/
  project-prompt.txt           The project description (default: todo app)
  standards.md                 Coding standards for the evaluator
state/                         Runtime data (gitignored)
  results.json                 Per-iteration metrics
  skill-versions/              Archived skill files per iteration
  pipeline-output/             Output from the last pipeline run
  measurements/                Raw token measurements per step
```

## Results

After optimization, inspect `state/results.json`:

```bash
# Latest iteration
cat state/results.json | jq '.iterations[-1]'

# Best result
cat state/results.json | jq '.best'

# Token progression
cat state/results.json | jq '[.iterations[] | {iteration, total_tokens, evaluator_score}]'
```

The best skill versions are automatically restored to `skills/` when the loop completes. All versions are preserved in `state/skill-versions/`.

## Customization

### Change the test project

Edit `config/project-prompt.txt` with any project description you want the pipeline to generate.

### Use your own coding standards

Either provide a reference project:

```bash
/optimize --reference-project ~/path/to/your/project
```

Or manually write `config/standards.md` with your conventions before running `/optimize`.

### Adjust the initial skills

Edit `skills/architect.md`, `skills/developer.md`, and `skills/evaluator.md` before starting. The optimizer will compress them from whatever starting point you provide.

## How the Ralph loop works

The [Ralph Wiggum technique](https://ghuntley.com/ralph/) feeds the same prompt to Claude repeatedly. Each iteration, Claude sees its previous work in the files and iteratively improves. The stop hook prevents the session from exiting and re-injects the optimization prompt until a completion condition is met.

In this plugin, the completion promise is `OPTIMIZED` — Claude outputs `<promise>OPTIMIZED</promise>` when it determines that further compression would degrade output quality.
