---
description: Project-wide base rules for Journey, enforcing git commit after every code modification.
---

# Journey Project Rules

## Git Commit Requirement

Every code modification performed in this repository MUST conclude with:

1. **Verify changes** — Run the relevant build/tests and check `git status` / `git diff` to ensure only intended files are included and no temporary artifacts remain.
2. **Create a git commit** — Stage the modified files and commit them with a clear, meaningful commit message summarizing *what* changed and *why* (subject line + concise bullet points when helpful).
