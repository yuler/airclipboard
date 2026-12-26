# AGENTS.md

Guidelines for coding agents working in this repository.

## Structure

Multi-platform encrypted clipboard sync. See [`README.md`](./README.md) for the product overview and [`docs/ARCHITECTURE.md`](./docs/ARCHITECTURE.md) for the full tech stack, E2EE spec, and routing design.

| Path           | Purpose                                                                  |
| -------------- | ------------------------------------------------------------------------ |
| `relay/`       | Rust blind relay (axum + tokio, single binary with embedded static web)  |
| `cli/`         | Go CLI / daemon / TUI                                                    |
| `macos/`       | Swift menu bar app                                                       |
| `ios/`         | Swift AppIntent + Share Extension                                        |
| `website/`     | Static landing page + installer (`website/public`)                       |
| `plugins/`     | Ecosystem plugins (e.g. `plugins/omarchy/`)                              |
| `spec/`        | Protocol docs + cross-language E2EE test vectors                         |
| `docs/`        | Architecture and ADRs                                                    |
| `docs/agents/` | Agent configuration (issue tracker, triage labels, domain docs)          |

## Common Tasks (`mise`)

Run `mise run menu` for the interactive picker, or invoke tasks directly:

| Task                          | Purpose                                                                          |
| ----------------------------- | -------------------------------------------------------------------------------- |
| `mise run check`              | Run lint + test across all modules                                               |
| `mise run cli:install`        | Build local CLI and symlink `~/.local/bin/airclipboard`                          |
| `mise run cli:install:prod`   | Download/cache production CLI from GitHub Releases and symlink it                |
| `mise run cli:status`         | Show active CLI binary (local vs prod) and version                               |
| `mise run macos:dev`          | Build Debug `AirClipboard Dev.app` in `macos/.build/` (Canary isolated) & launch |
| `mise run macos:install`      | Build local Release `AirClipboard Dev.app` into `/Applications/` & launch        |
| `mise run macos:install:prod` | Download latest production DMG from GitHub Releases into `/Applications/`        |
| `mise run ios:gen`            | Generate `ios/AirClipboard.xcodeproj` via XcodeGen                               |
| `mise run website:dev`        | Serve `website/public` locally with Bun                                          |

## Rules

### Git & PR Workflow

- **PR-first development**: All development must go through Pull Requests (PRs). Work on dedicated feature/bugfix branches; do not push directly to `main`.
- **Worktree workflow**: When writing code or experimenting with features, always run `git fetch origin main` first and create a new branch in a `git worktree` from `origin/main` (e.g. `git worktree add -b <branch> .worktree/<name> origin/main`; never branch from a potentially stale local `main`). Keep worktrees under `.worktree/` (gitignored) at the repo root, and remove the worktree immediately once the work is done and the PR is opened.
- **Commit & PR title format**: `emoji [scope] The main change` — example: `✨ [relay] Add per-channel TTL eviction`. PR title follows the exact same format.
- **No agent trailers**: Do not add agent trailers to commits (`Made-with:`, `Co-Authored-By: Claude`, Cursor, etc.). Message body only when it adds real context.
- **Auto-PR on completion**: Once a feature or bugfix is implemented and verified (checks/tests pass), commit, push the branch, create a PR, and remove the worktree automatically unless the user explicitly says not to.

### Code & Architecture

- **Simplicity first**: Keep everything from design to code as simple as possible. Avoid speculative over-engineering.
- **File size limit**: Keep each agent-authored file under 5,000 tokens (bytes ÷ 4). Lockfiles and generated code sit outside this limit. Split a file that would cross it by responsibility: one module per concern, helpers and types in a sibling file, and a one-line pointer in the original naming the new path.
- **E2EE test vectors**: Any change to the crypto layer (key derivation, AES-256-GCM payload format, AAD fields) must update `spec/crypto-test-vectors.json` and pass the cross-language vector tests in all affected subprojects before merging.

### Agent Behavior & Formatting

- **Clarify before assuming**: If something is unclear, ask questions.
- **Restricted skills**: Do not use superpower or other speculative-driven skills unless explicitly declared.
- **Table alignment**: Markdown tables must be auto-aligned (pad columns so pipes line up).

## Agent skills

### Issue tracker

Issues live in GitHub Issues (`yuler/airclipboard`), managed via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default five-role triage vocabulary (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout (`GLOSSARY.md` at repo root, ADRs in `docs/adr/`). See `docs/agents/domain.md`.

### Prototyping

Use the `prototype-layout-board` skill (`/prototype-layout-board`) to build and iterate on multi-platform UI layout boards under `prototypes/` before implementing client UIs.

