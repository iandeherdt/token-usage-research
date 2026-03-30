---
description: "Start token optimization loop for the skill pipeline"
argument-hint: "[--reference-project PATH] [--max-iterations N] [--model MODEL]"
allowed-tools: ["Bash(${CLAUDE_PLUGIN_ROOT}/scripts/setup-optimize.sh:*)", "Bash(${CLAUDE_PLUGIN_ROOT}/scripts/measure-pipeline.sh:*)", "Bash(${CLAUDE_PLUGIN_ROOT}/scripts/extract-standards.sh:*)", "Bash(mkdir -p state/skill-versions/*)", "Bash(cp skills/* state/skill-versions/*)", "Read(skills/*)", "Read(state/*)", "Read(config/*)", "Edit(skills/*)", "Edit(state/results.json)", "Write(skills/*)", "Write(state/results.json)"]
hide-from-slash-command-tool: "true"
---

# Token Optimizer Command

Execute the setup script to initialize the optimization loop:

```!
"${CLAUDE_PLUGIN_ROOT}/scripts/setup-optimize.sh" $ARGUMENTS
```

You are now in a token optimization loop. Each iteration you must:

1. Run the measurement pipeline to test current skills
2. Read the results and evaluator feedback
3. Update results.json with this iteration's data
4. Decide: continue optimizing or stop (output `<promise>OPTIMIZED</promise>`)
5. If continuing: rewrite skills to reduce token usage while keeping evaluator score >= 75
6. Archive skill versions and report metrics

Follow the detailed instructions in the meta-prompt above. Work methodically — measure first, then optimize.

CRITICAL: Do NOT output `<promise>OPTIMIZED</promise>` until you have genuinely converged on an optimal solution. Do not lie to exit the loop.
