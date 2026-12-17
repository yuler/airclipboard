# Releasing

AirClipboard uses independent tag-driven release lines so each platform can ship on its own cadence without forcing unrelated clients to upgrade.

## Release Lines

| Line      | Tag              | Workflow                                | Artifacts                                                                           | GitHub `--latest` | Pages Manifest                     |
| --------- | ---------------- | --------------------------------------- | ----------------------------------------------------------------------------------- | ----------------- | ---------------------------------- |
| `desktop` | `desktop-vX.Y.Z` | `.github/workflows/release-desktop.yml` | Signed & notarized DMG (with bundled CLI), `SHA256SUMS`, `appcast.xml`, `*.delta`   | Yes               | `/releases/desktop/latest.json`    |
| `cli`     | `cli-vX.Y.Z`     | `.github/workflows/release-cli.yml`     | Standalone `linux-{amd64,arm64}` & Developer ID signed `darwin-{amd64,arm64}`, sums | No                | `/releases/cli/latest.json`        |
| `ios`     | `ios-vX.Y.Z`     | `.github/workflows/release-ios.yml`     | TestFlight upload (`MARKETING_VERSION=X.Y.Z`) + GitHub Release notes                | No                | `/releases/ios/latest.json`        |
| `relay`   | `relay-vX.Y.Z`   | *(planned)*                             | Prebuilt binary / Docker image                                                      | No                | `/releases/relay/latest.json`      |
| `android` | `android-vX.Y.Z` | *(planned)*                             | APK                                                                                 | No                | `/releases/android/latest.json`    |

Each release workflow publishes an immutable GitHub Release titled `<tag>` and then triggers `.github/workflows/pages.yml` (`scripts/pages-latest-json.sh`) to regenerate the `releases/<line>/latest.json` manifests (and `releases/desktop/appcast.xml`).

## Desktop vs. CLI Versioning

`desktop` and `cli` are versioned independently and do **not** need to stay in lockstep:

- **Bundled CLI in `AirClipboard.app`**: Every `desktop-vX.Y.Z` build compiles `cli/` from the same commit into `AirClipboard.app/Contents/Helpers/airclipboard` with `Channel=desktop` and `Version=X.Y.Z`. Because `.app` bundles are code-signed and notarized as a unit, the bundled CLI always upgrades with the app.
- **Standalone CLI**: Every `cli-vX.Y.Z` release builds standalone Linux and macOS binaries with `Channel=cli` and `Version=X.Y.Z`.
- **Runtime compatibility**: `AirClipboard.app` attaches to an existing daemon based on the Unix socket `api_version` (see `spec/PROTOCOL.md`), not exact semver equality.
- **Switching on macOS (`~/.local/bin/airclipboard`)**:
  - `install.sh` (macOS default) installs `/Applications/AirClipboard.app` and replaces `~/.local/bin/airclipboard` with a symlink to `AirClipboard.app/Contents/Helpers/airclipboard`.
  - `install.sh --cli` (or `AIRCLIPBOARD_CLI_ONLY=1`) replaces `~/.local/bin/airclipboard` with the standalone `cli-v*` binary without touching `AirClipboard.app`.
- **Inspecting and upgrading**:
  - `airclipboard --version` prints both build channel and install mode (for example `0.1.0 (cli, standalone)` or `0.1.0 (desktop, bundled)`).
  - `airclipboard upgrade` routes automatically: bundled `.app` installs check `releases/desktop/latest.json` and replace `AirClipboard.app`; standalone installs check `releases/cli/latest.json` and replace the binary in place. Transient network errors (such as `EOF`) are retried automatically, with a read-only fallback to the GitHub Releases API if `latest.json` is unreachable.

When shipping `desktop` and `cli` together (for example, on a minor milestone), you may optionally align their version numbers for convenience, while still letting patch releases diverge independently.

## Cutting a Release

### Interactive TUI (Recommended)

```sh
# Preview planned tags and commits without tagging or pushing
mise run release -- --dry-run

# Tag origin/main and push to trigger GitHub Actions
mise run release
```

`scripts/release.sh` fetches `origin/main` and all tags, then opens a single-screen TUI table:

- `Space` / `Tab`: toggle a release line (`a` toggles all)
- `←` / `→` (or `h` / `l`): cycle `patch` / `minor` / `major` for the current row
- `p` / `m` / `M`: batch-set all selected rows to `patch` / `minor` / `major`
- `e`: enter a custom `X.Y.Z` for the current row
- `=`: align all selected rows to the same `X.Y.Z`
- `Enter`: review commits since each previous tag and confirm push

Tags are always created directly on `origin/main`, so local branch state or uncommitted files do not block a release.

### Manual Tagging

```sh
git fetch origin main --tags
git tag cli-vX.Y.Z origin/main
git push origin cli-vX.Y.Z
```

### Local Builds & Manifest Refresh

- Local builds: `VERSION=X.Y.Z mise run cli:release` (`cli/.build/release/`) or `VERSION=X.Y.Z mise run macos:release` (`macos/.build/release/`). Credentials are read from `.env` (see `.env.example`); without them, macOS signing falls back to ad-hoc.
- Manual manifest refresh (after editing a GitHub Release by hand): `gh workflow run pages.yml --ref main`.
