# Git Workflow

- Check `git status --short --branch` and `git worktree list` before starting.
- Use a named task branch. Determine its base and merge or PR target from the task and repository conventions; do not assume branch names.
- Reuse a checkout only when it is clean and on the task branch; otherwise use a separate worktree. Create task worktrees only at `.agents/worktrees/<task>`.
- Record the task branch, base revision, target branch, and worktree path in the handoff.
