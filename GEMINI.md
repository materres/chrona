---
description: Project-wide base rules for Chrona, enforcing git commit and GitHub push after every code modification.
---

# Chrona Project Rules

## Git Commit & Push Requirement

Every code modification performed in this repository MUST conclude with:

1. **Verify changes** — Run the relevant build/tests and check `git status` / `git diff` to ensure only intended files are included and no temporary artifacts remain.
2. **Create a git commit** — Stage the modified files and commit them with a clear, meaningful commit message summarizing *what* changed and *why* (subject line + concise bullet points when helpful).
3. **Push to GitHub** — Push the commit(s) to the `origin` remote (`git push origin HEAD` or the active branch) so GitHub stays in sync. If `git push` cannot complete (e.g., network/auth issue), report the exact error clearly to the user.
