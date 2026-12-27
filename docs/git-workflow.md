# Git Workflow: Merge vs. Rebase vs. Squash

## Comparison in `git log --oneline --graph`

| Strategy | Graph Shape | History Behavior | When to Use |
| :--- | :--- | :--- | :--- |
| **Merge (`--no-ff`)** | Diamond / branching loop (`*   Merge PR`, `|\`, `| *`) | Preserves exact branch topology and original commit hashes. | Keeping full context of multi-commit feature branches. |
| **Rebase** | Straight linear line (`*` on top of `*`) | Replays branch commits on top of latest `main` with new hashes; no merge commit. | Keeping a clean linear history on private feature branches before PR. |
| **Squash (`rebase -i`)** | Single commit on `main` | Collapses incremental WIP commits into one atomic Conventional Commit. | Cleaning up small commits before merging a PR. |

## Visual Examples (`git log --oneline --graph`)

**Merge commit:**
```text
*   697c3be Merge pull request #1 from Eitan-Sheer/feat/ops-scripts
|\
| * 4ed1c62 feat(scripts): add bootstrap, healthcheck, backup, and status scripts
|/
* cb03f9f feat(app): shortlink api with health, readiness, version and metrics endpoints
```

**Rebase / Squash (Linear):**
```text
* d4e5f6a docs(ops): add systemd deployment runbook and linux troubleshooting guide
* 697c3be Merge pull request #1 from Eitan-Sheer/feat/ops-scripts
* cb03f9f feat(app): shortlink api with health, readiness, version and metrics endpoints
```

## Golden Rule
Never rewrite history (`rebase` / `push --force`) on shared branches like `main`. Only rebase private feature branches.
