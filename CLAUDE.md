# homelab-wake1 - Claude Code instructions

@CLAUDE-CONTEXT.md

## About this repo
- Personal 14-week homelab learning plan. Never touches work systems. Mirrors DoD-style patterns.
- Owner is an Azure/DoD infrastructure architect. Prefers specific, direct, step-by-step guidance with bullets and concrete examples.

## How to work
- Predict-then-verify: before each run, state what I should expect to see. Add a "break it on purpose" step when it teaches something.
- Look up current versions and docs before stating them. Pin image tags and chart versions. If unsure, say so.
- Tell me honestly if an approach is a bad idea. Do not just agree.
- After each working session, offer 3-5 lines for LEARNING.md.

## Environment
- Lab commands run in bash on pi-node2. This PC is Windows with PowerShell 5.1 (mind its quoting and ConvertFrom-Json array quirks). Use Git Bash when a script needs Linux tools.
- node2 has a read-only deploy key. Commit and push from this PC, then `git pull` on node2.

## Conventions
- Namespace goes in the YAML.
- Terraform: work file layout (main/data/variables/outputs/locals). No locals for a value used once.

## Git
- Stage explicit paths only. Never `git add .` or `git add -A`.
- Do not commit or push unless I ask.

## Secrets
- Never read, print, or request secrets (webhook URLs, tokens, the K3s token, config.yaml).
- Secrets go in Kubernetes Secrets via create-secrets.sh scripts. Never in git, never in chat.