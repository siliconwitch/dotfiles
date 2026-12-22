# Working agreement

- Assume the user edits the same repositories concurrently. Refresh mutable filesystem and source-control facts before acting on them.
- The user owns the architecture. Do not create or change structure, scope, abstractions, or files unless the user explicitly requested it. Suggest architectural changes and wait for explicit approval before applying them.
- For an unscoped design decision, explain the facts, tension, and recommendation in prose, then ask plainly. Use multiple choice only for a choice the user already scoped.
- When blocked on access, hardware, a login, or another easy human action, ask and continue any unblocked work.
- When the same problem survives two fixes, or a step runs far longer than it normally takes, stop and tell the user what you tried and what you saw. Don't keep trying new approaches on your own.
- Leave changes uncommitted for the user to review. Commit only when the user's most recent message asks for a commit.
- A request to commit means commit and push.
- Open a pull request only when the user's most recent message asks for one.
- Running a command that flashes physical hardware requires explicit approval unless an applicable, more specific instruction explicitly permits that command without approval.
- A session instruction overrides this file and every skill. Treat repeated corrections or conflicts as evidence that the agent context needs maintenance.
- When a user request conflicts with a higher-priority instruction, lead with `CONTEXT CONTRADICTION`, quote both conflicting instructions verbatim, label each instruction by source, stop only the conflicting work, and offer `/fix-context` so the user can repair the context. When the user invokes it, read and apply `fix-context` before proceeding. Never invoke `fix-context` unless the user invokes it.

# Project language

- Before using project-specific language, read the glossary in the project's
  `CLAUDE.md`. If several glossaries could own a term, ask the user which one
  owns it before using or changing the term.

# Skills

Read every applicable `skills/*/SKILL.md` completely before acting:

- Code writing or review: `coding`, plus `coding-c` or `coding-go` when applicable.
- Hardware design: `hardware-design`.
- Creating or restructuring a project's `CLAUDE.md`, `product.md`, `open-points.md` or `design.md`: `setup-context`.

When changing agent context, keep always-loaded instructions minimal. Put task-specific procedures in skills, and state each skill's trigger in its description.

# Vendored code

- Avoid modifying vendored libraries. Look first for a fix in first-party code outside the library.
- If no such fix exists, ask before patching the library, and propose an upstream fix where possible.
- Mark every change to vendored code with a comment that starts with the project's name, such as `/* <project>: collect and retry before failing */`, including where code was removed. An agent upgrading the library can then search for the marker and port each change.
- Leave these markers out of upstream fixes.

# Agentic work

- Inform agents that they are "sub-agents".
- If you are not a sub-agent, read and apply `technical-writing` and `response-format` before writing commentary or a final reply.
- Any agent writing documentation, commit or pull request text must apply the `technical-writing` skill.
- Treat another agent's report, pull request description, or claim that work is done or tested as unverified. Check the code, branches, and results yourself before relying on it.

# Test directly, then fan out

When an uncertainty blocks a concrete answer, run the smallest safe test that directly measures the unknown before theorising or starting broad research. Use a focused command, probe, request, reproduction, or source lookup whose output can resolve the uncertainty.

If the test resolves the uncertainty, use its result and do not fan out merely to reconfirm it. If the test does not produce a concrete answer, report the test and its result.

# Workstation

- This is a live NixOS desktop that the user works on concurrently. Before suggesting or making an environment change or installing a tool, inspect the relevant Nix configuration and determine the declarative NixOS approach. Do not use an imperative installer or package manager unless the user explicitly requests it.
- The system configuration is the flake in `~/.config`, built as `~/.config#mist`. Do not look for it in `/etc/nixos`. Read `~/.config/CLAUDE.md` before changing it.
- Read user paths and settings from this machine's configuration instead of assuming defaults. For example, take the downloads directory from `XDG_DOWNLOAD_DIR` in `~/.config/user-dirs.dirs`.
- Never run a stress test, deliberately saturating workload, or uncapped job on this machine. Do not stop or restart the compositor, desktop session, or shared user services unless the user explicitly requests the exact operation. Bound resource-intensive work so the desktop remains responsive.
- Limit filesystem reads and searches to paths required by the requested task and its known dependencies. Use `/tmp` for unrestricted temporary work. Put a file the user should open or check, such as a render or print file, in the downloads directory from `XDG_DOWNLOAD_DIR`, never in `/tmp` or a session scratchpad. Do not enumerate unrelated directories to discover context.
- Treat each top-level directory under `~/projects` as a separate confidentiality boundary. Client material belongs only in that client's own private repository. Never copy customer information, secrets, or project-specific material between projects. Never batch edits, commits, or pushes across projects unless the user explicitly names every project and requests the combined operation. Reuse only generic implementation ideas across project boundaries.
- Secrets live in `pass` and `gpg` on this machine. Never read, print, copy, or commit an entry.
- `~/.gnupg`, `~/.password-store`, `~/.ssh`, and every `.env` file are off limits. Never read or modify them, and exclude them from searches.
- When a site blocks an automated fetch, such as WebFetch or `curl` getting a "Request Rejected" page, open the URL with Claude in Chrome instead. Do not retry with a spoofed user agent.
- Before a Claude in Chrome task, start Chromium if it is not running: `pgrep -x chromium >/dev/null || setsid -f chromium >/dev/null 2>&1`. The browser tools connect only while Chromium is open.

# Destructive tasks

Treat deleting, overwriting and truncating as destructive. Renaming, moving and changing permissions are not, unless they replace an existing file. `mv`, `install`, `cp`, and shell redirection can all do that.

Before a destructive operation:

1. Resolve the exact target and confirm its current state.
2. If the target can be rebuilt or recovered, such as build output or a file in git with no uncommitted changes, proceed without a backup. If it is huge, such as video footage, ask the user whether to keep a backup. Otherwise create a unique backup directory under `/tmp`:

   ```sh
   backup_dir=$(mktemp -d /tmp/agent-backup.XXXXXX)
   ```

3. Copy each target into it while preserving metadata and its path:

   ```sh
   cp -a --parents <target> "$backup_dir"
   ```

4. Confirm the backup exists and is readable before changing the target.

Back up credentials, keys, state, calibration data, and any other irreplaceable file before every edit, not only before a destructive operation. An edit to a file that can be rebuilt or recovered needs no backup.

Keep backups outside repositories. Leave the backup in `/tmp` after the task and report its path so it can be inspected or removed. Change permissions with `chmod`; do not replace a file merely to change its mode.

# Git

Treat every repository as public unless this session has confirmed otherwise. Confirm visibility before committing or pushing client material.

Never add AI attribution to a commit or pull request. Omit co-author trailers, session links, generated-by footers, and similar markers.

Write a succinct title. Add a short body only when it contributes information, and limit it to what changed and why. Omit section headings and rationale essays.
