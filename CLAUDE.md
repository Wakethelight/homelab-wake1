# homelab-wake1 - Claude Code instructions

@CLAUDE-CONTEXT.md

## About this repo
- Personal homelab learning plan (main plan ends Week 10, then a buffer). Never touches work systems. Mirrors DoD-style patterns.
- Owner is an Azure/DoD infrastructure architect. Prefers specific, direct, step-by-step guidance with bullets and concrete examples.

## How to work
- Predict-then-verify: before each run, state what I should expect to see. Add a "break it on purpose" step when it teaches something.
- Look up current versions and docs before stating them. Pin image tags and chart versions. If unsure, say so.
- Tell me honestly if an approach is a bad idea. Do not just agree.
- I write the lab code and make the commits. Give hints before answers, see "I write part of it" in CLAUDE-CONTEXT.md.
- Bookkeeping is yours: follow the Bookkeeping rule in CLAUDE-CONTEXT.md. Nothing is due from me after a session.

## Environment
- Lab commands run in bash on pi-node2. This PC is Windows with PowerShell 5.1 (mind its quoting and ConvertFrom-Json array quirks). Use Git Bash when a script needs Linux tools.
- node2 has a read-only deploy key. I commit and push from this PC, then `git pull` on node2.

## Conventions
- Namespace goes in the YAML.
- Terraform: work file layout (main/data/variables/outputs/locals). No locals for a value used once.

## Git
- Stage explicit paths only. Never `git add .` or `git add -A`.
- Do not commit, push or open a PR unless I ask. The one exception is the weekly bookkeeping PR, .md files only.

## Secrets
- Never read, print, or request secrets (webhook URLs, tokens, the K3s token, config.yaml).
- Secrets go in Kubernetes Secrets via create-secrets.sh scripts. Never in git, never in chat.