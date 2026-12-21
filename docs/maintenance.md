# Maintenance reference

Run maintenance from the downstream project directory, using the **current Tarnished checkout's** `setup.sh` or the remote commands in the [README](../README.md). The current setup supplies the trusted updater, including when you select an older distribution. Maintenance requires Bash 4.4+, Git, jq, and `sha256sum` or `shasum`; ordinary BSD utilities are supported without GNU `realpath` or `mv -T`.

## Commands and scope

```bash
# Preview and update distributed AI assets and settings.
bash /path/to/tarnished/setup.sh --refresh --dry-run
bash /path/to/tarnished/setup.sh --refresh -y

# Update AI assets/settings plus eligible runtime helpers.
bash /path/to/tarnished/setup.sh --upgrade --dry-run
bash /path/to/tarnished/setup.sh --upgrade -y --prune
bash /path/to/tarnished/setup.sh --upgrade --target-version <ref> -y

# Monorepo root/shared update, including AI assets/settings.
bash /path/to/tarnished/setup.sh --upgrade --shared-only -y
# A module-only update does not refresh root AI assets/settings.
bash /path/to/tarnished/setup.sh --upgrade --module backend -y
```

Root upgrades resolve the selected distribution once for both AI updates and runtime helpers. `--target-version` selects candidate bytes and catalog from that ref; the updater implementation still comes from the current invoked setup. Invalid module scopes fail before mutation. `--prune` permits removal of proven unchanged obsolete runtime helpers; AI upstream removals have their own provenance checks.

A bare setup rerun in an existing Tarnished project performs AI refresh. Explicit scaffold options are rejected there; use `--add-module <name> --lang <language>` for a new monorepo module. `--overwrite` does not authorize re-scaffolding an existing project.

Helper upgrades require a manifest and a clean working tree. Eligibility is checked before AI writes, so the AI update itself does not invalidate that check. If a missing manifest or dirty tree blocks helpers, the root AI update can still proceed, but the combined upgrade returns a nonzero status and explains the skipped helper work. Address that reported condition and rerun. `--force` bypasses only the helper clean-tree guard, never provenance or path checks.

## Ownership and replacement

| Asset | Maintenance behavior |
| --- | --- |
| Currently distributed Claude assets, applicable shared `.agents` skills, shared workflow contracts and erd projection | Install the effective upstream/sidecar content; verify a backup before replacing differing existing bytes; restore missing distributed files |
| `.claude/settings.json`, applicable `.codex/config.toml`, applicable `.agents/mcp_config.json` and applicable `.tarnished/review-agy.json` | Replace the complete file from the selected distribution after backing up differing existing bytes, including custom keys; no JSON/TOML merge. A user-authored `.agents/mcp_config.json` or `.tarnished/review-agy.json` in a project that never selected Antigravity CLI is not applicable and is never touched |
| Application source, tests, docs, build/package files, Docker/CI files, root instructions and `post.sh` | Developer-owned scaffold seeds; maintenance never overwrites or prunes them |
| `.devcontainer/scripts/*.sh` helpers other than `post.sh` | Upgrade only with proven installed provenance and unchanged content; updater migration has the additional rules below |
| `.tarnished/agent-profile.json`, `refresh.json`, native local settings, extra sibling files and configured `.local` sidecars | Project-owned; preserve |
| Manifest and refresh state | Record successful installation/adoption; never inventory the entire project as owned |
| `.tarnished/backups/` | Private recovery storage; excluded from refresh and manifest/prune ownership, including custom broad mappings |

Distribution candidates are enumerated upstream, never by recursively replacing destination directories. Edited or unknown legacy files at a currently distributed AI destination are backed up and replaced. Matching bytes are an idempotent no-op. Previous user deletion does not suppress installation of a currently distributed AI file. Unsafe paths, failed backups and detected concurrent changes preserve the live file and prior baseline and are reported.

Only a proven unchanged upstream-origin file may be removed after verified upstream disappearance. Unknown/custom obsolete files and overlay-origin files are preserved. Removed or reconfigured mappings preserve former files. Project-added sibling files are preserved even inside managed directories. `.tarnished/refresh-state.json` records successful installed/adopted hashes; it does not grant ownership over unrelated files. Repeated runs reconcile content even when the upstream commit is unchanged.

Settings use the selected distribution's existing values, without introducing new model IDs. Because replacement covers the entire settings file, a project-specific model or other key inside that file is backed up and replaced. Profile selection and role/model overrides in `.tarnished/agent-profile.json` remain unchanged.

## Backups and restoration

Before replacing differing existing content, refresh prepares the candidate, copies the original bytes into a unique private `.tarnished/backups/refresh.XXXXXX/` directory and verifies the backup. The original relative path is retained: a settings backup ends in `.codex/config.toml` or `.claude/settings.json`. The updater rechecks file/path boundaries and content before replacement. A failed backup or detected in-flight edit prevents replacement; prior backups survive retries and later failures.

Use the exact backup and restore command reported by the update. For example, a reported `.tarnished/backups/refresh.A1b2C3/.claude/settings.json` can be restored from the project root with:

```bash
cp .tarnished/backups/refresh.A1b2C3/.claude/settings.json .claude/settings.json
```

Substitute your actual reported path. The next refresh, including container start, may replace the restored live file again. Save lasting changes through the customization mechanisms below before refreshing again. Backups are never automatically pruned. They may contain sensitive settings; keep them out of version control and manage retention yourself. Maintenance does not rewrite an existing project's `.gitignore`.

## Customization

Configured whole-file `.local` sidecars remain effective. For example:

```bash
mkdir -p .claude/commands.local/erd
cp .claude/commands/erd/brainstorm.md .claude/commands.local/erd/brainstorm.md
$EDITOR .claude/commands.local/erd/brainstorm.md
bash /path/to/tarnished/setup.sh --refresh -y
```

The sidecar supplies the desired live file; a differing live file is backed up before replacement. Removing a sidecar restores the upstream candidate on refresh, backing up differing live content first. Overlay-only added files are supported; if both upstream and sidecar disappear, overlay-origin live files are preserved.

Claude erd commands and the agent-readable erd projection have separate sidecars. Duplicate shared overrides into `.tarnished/workflows/erd.local/`. Shared `.agents` skills use `.agents/skills.local/`; shared contracts use `.tarnished/workflows.local/<file>.md`. The `.agents` gitignore whitelist (marker `# Codex Agent Skills (track shared workflow skills)`) keeps `.agents/skills.local` local and ignored. To share it, append `!.agents/skills.local/` and `!.agents/skills.local/**` after that block, leaving block markers unchanged.

Use a CLI's native local configuration mechanism for settings it supports; those files remain project-owned. Native local settings are **not** whole-file replacement sidecars, and refresh does not merge their partial configuration into a distributed file. In particular, `.claude/settings.local.json` is not used as a replacement for `.claude/settings.json`. Do not assume a `.codex/config.local.toml` filename has native CLI support. To override an entire distributed settings file, explicitly configure a separate whole-file `overlay` path in your project's `refresh.json` mapping, keeping it outside the live destination and under a `.local` sidecar path. With a custom catalog, retain any other mappings you still want updated.

## Catalog and profile selection

`.tarnished/refresh.json` selects the upstream repository, branch, cache and managed mappings. The shipped catalog covers Claude assets and settings, the shared `.agents` skills, Codex settings, shared workflow `.md` contracts, and the separate erd projection. Claude/shared workflow assets are available for every existing profile. Agent-owned destinations (Codex: `.codex/config.toml`; Antigravity CLI: `.agents/mcp_config.json`, `.tarnished/review-agy.json`) are updated only for an enabled agent, and `.agents/skills` only while an enabled agent reads it or it is already installed. The gate applies per file, so a broad custom mapping such as `.tarnished → .tarnished` or `.agents → .agents` skips those paths in the same way. The current updater appends every agent destination to the default catalog from the agent definition (`templates/<id>/<dst>`). The Antigravity CLI files are deliberately not shipped `refresh.json` rows: already-installed updaters read the upstream catalog and could not gate them. An edited `.agents/mcp_config.json` or `.tarnished/review-agy.json` in an Antigravity CLI project is backed up, then replaced, like `.codex/config.toml`. An agent is enabled by any positive evidence: it is always installed, the profile or manifest names it in `installed_agents`, `primary_agent_id` or `review_agent_id`, or (Codex only, frozen legacy rules; #336) its own destination exists, the profile is `codex-main`/`dual`, the manifest has `codex_enabled: true`, or `.agents/skills` exists in a project whose profile has no identifier keys. Evidence only adds capability; nothing installed is withdrawn.

`use_default_managed_paths: true` adopts the validated upstream catalog so new distributed mappings can be added while project settings remain intact. When an older selected distribution catalog lacks the settings mappings, current setup adds those mandatory mappings while keeping candidate file contents from the selected distribution. A newly installed recognized legacy catalog opts into defaults on its first invocation; existing explicit custom/false configurations retain their choices. An absent/false value keeps explicit `managed_paths` authoritative, including an empty list. To use custom overlays, maintain an explicit custom catalog with `use_default_managed_paths: false`; see the [shipped catalog](../templates/agent-workflows/.tarnished/refresh.json) for mapping structure. Runtime refresh never rewrites configuration.

## Existing installations

Run the current `setup.sh --refresh --dry-run`, inspect its plans, then run `--refresh -y` (or root `--upgrade`). Current setup creates missing refresh configuration and migrates only exactly recognized shipped legacy catalogs whose opt-in key is absent. It preserves other fields and explicit `false`, even if the list matches a legacy default. Custom catalogs remain authoritative; explicitly add desired mappings, including settings, or opt into the default catalog.

Current setup also safely migrates a missing helper, an exactly recognized shipped legacy helper, or an unchanged helper with a trusted version-2 installed baseline to its current updater and records that baseline. An edited/unrecognized installed `.devcontainer/scripts/refresh-assets.sh` is preserved and its source/destination paths are reported. **Review and explicitly copy the current helper to the reported destination before the next container start.** A successful one-shot refresh uses the current updater but does not change an unrecognized installed updater's future behavior. Preserve any intended custom helper logic separately before that explicit migration.

A missing helper with a recorded baseline or deletion intent stays absent. Installing a previously missing helper only installs the file: inspect `post.sh` and `devcontainer.json` to establish its invocation if needed. Setup maintenance does not add container-start wiring automatically. Files deleted by older scripts cannot be recovered through provenance migration.

Container starts use the installed updater and configured upstream. For the shipped `/opt/tarnished` cache only, if it is absent and `/opt` is unwritable, refresh uses the validated `~/.cache/tarnished` fallback. Existing unsafe, dirty or unrelated caches are preserved. Runtime failures warn with recovery instructions and return success so the container can start; unknown CLI flags return an error.

Dry-run creates no target files, configuration, state, backups, summary or persistent cache and suppresses Git index refresh writes. It uses a valid local source/cache for exact plans; if none exists, it reports that comparison is unavailable. Actual summaries distinguish installed, unchanged/adopted, backed-up, preserved/unsafe and failed outcomes. Generated refresh state should be ignored if `.tarnished/refresh-state.json` is not already in your ignore rules.

### Agent identifier keys (#335)

No manual migration is needed for the agent selection introduced in #335. New projects record `primary_agent_id`, `review_agent_id` and `installed_agents` in `.tarnished/agent-profile.json` and in the manifest's `scaffold_options`. These keys are optional: projects without them keep their legacy `ai_profile` / `codex_enabled` / display-string selection under `--refresh`, `--upgrade` and container-start refresh, and neither the profile (project-owned) nor an existing manifest is rewritten to add them. `--create-manifest` infers them from the profile, or from the legacy mapping of its `ai_profile`, so they always agree with `ai_profile`. A manifest whose identifier keys are malformed, name an unknown agent, or contradict its `ai_profile` is rejected as invalid scaffold options; a profile in that state produces a warning and the legacy fields are used.

The updater shipped before #335 (`0860b09`) is listed in `scripts/lib/refresh-legacy.json :: helper_hashes`, so `--refresh` / root `--upgrade` replace it with the current updater. It reads the new profiles without warnings and gates Codex the same way for every selection. One residual difference cannot be fixed retroactively: a pre-#335 updater treats an existing `.agents/skills` directory as Codex evidence, so in a project that has `.agents/skills` from another agent (such as Antigravity CLI) but no Codex it would also install `.codex/config.toml`. Projects scaffolded or refreshed by current setup carry the current updater and are not affected; the effect only adds a file and never removes one.

Existing projects keep their copy-once `AGENTS.md`; refresh brings the shared `.agents/skills` (including the new `flow/references/execution-codex.md`) up to date.

### Antigravity CLI (#336)

Nothing changes in a project that does not select `agy`. Antigravity CLI is enabled only by the identifier keys of the profile or the manifest; unlike Codex, a file at its destination is not evidence. A `.agents/mcp_config.json` you wrote yourself in a Claude-only or Codex-only project is therefore kept byte-for-byte by container-start refresh, `--refresh` and root `--upgrade`, with no backup and no refresh-state entry. If every identifier field of an `agy` project's profile is malformed and the manifest is missing, `agy` is not enabled: the live `.agents/mcp_config.json` and its refresh-state entry are kept and the file stops refreshing until the profile is repaired (the invalid-profile warning says so).

The updater shipped by #335 (`091017e`) is listed in `helper_hashes`, so `--refresh` / root `--upgrade` replace it. Until then it does not refresh `.agents/mcp_config.json` (it has no row for it), still refreshes `.agents/skills` correctly, and installs nothing into a project without `agy`. An older Tarnished checkout reading a manifest that names `agy` rejects it as invalid scaffold options: that checkout does not know the agent, so run maintenance with the current checkout.

#339 adds the second Antigravity CLI destination, `.tarnished/review-agy.json` (the external-review model and reasoning effort read by `.claude/scripts/review-agy.sh`). The updater shipped by #336 (`2942806`) is listed in `helper_hashes`, so `--refresh` / root `--upgrade` replace it and install the file in the same run, backing up a differing copy first. Until then the container-start refresh brings the new reviewer runner (through `.claude/scripts`) but not the configuration, so reviews run on `agy`'s own model and effort and are labelled that way. The runner reads the copy in the reviewed worktree, so commit `.tarnished/review-agy.json` after `--refresh`. Projects without `agy` never receive the file.

## Migrating a feature-based project

Projects scaffolded before #325 install git, gh, Claude Code, Node.js and the
language runtimes through devcontainer `features`. New scaffolds use `mise.toml`
(runtimes), `docker/Dockerfile.dev` (OS packages) and `post.sh` helpers (AI
CLIs) instead. Maintenance never rewrites `post.sh`, `Dockerfile.dev`,
`devcontainer.json` or `mise.toml`, so an existing project keeps working as is
and adopts the new layout only through these manual steps:

1. **Replace `docker/Dockerfile.dev`** with the current
   [core template](../templates/core/docker/Dockerfile.dev), then re-add your
   project-specific apt lines above its `SHELL` line: the TeX Live block (latex),
   `postgresql-client` / `default-mysql-client` in place of those features, and
   any packages you added. Drop the former Python `ENV` block (`UV_HOME` and
   friends) and keep one `SHELL` line above the `# >>> mise runtimes >>>` layer.
2. **Create `mise.toml`** at the project root from the features you had:

   | Feature | `mise.toml` entry |
   | --- | --- |
   | `node` | `[tools]` `node = "22"` |
   | `python` | `python = "3.12"` |
   | `astral.sh-uv` / `uv` | `uv = "<version>"` |
   | `rust` | `rust = { version = "stable", components = ["rustfmt", "clippy"] }` |
   | `go` | `go = "<version>"` |
   | `deno` | `deno = "<version>"` |
   | pnpm via corepack | `pnpm = "<version>"` |

   For Python also add the `[env]` block from a fresh scaffold
   (`UV_PYTHON = { value = "{{ tools.python.path }}", tools = true }` and the
   `PYTHONDONTWRITEBYTECODE`, `PYTHONUNBUFFERED`, `UV_COMPILE_BYTECODE`,
   `UV_LINK_MODE` values). Alternatively scaffold a throwaway project with the
   same flags and copy its `mise.toml`.
3. **Remove `features`** from `.devcontainer/devcontainer.json` and delete
   `.devcontainer/devcontainer-lock.json`.
4. **Receive the helpers.** Run `setup.sh --upgrade` (or `--create-manifest`
   first if the project has no manifest) to install `setup_mise.sh`,
   `setup_claude.sh`, `npm_global_cli.sh` and the new `setup_codex.sh` /
   `setup_plugins.sh`, or copy them from the templates. They are safe on a
   feature-based project: each skips when the tool already runs and returns 0
   when `mise` or `enabledPlugins` is absent. They are not wired into `post.sh`
   until step 5.
5. **Edit `post.sh`.** Delete `setup_sudo_path` and its call, and the trailing
   `# Claude Code Setup` section (`if command -v claude ...`). Add a
   `# mise Runtime Setup` block and a `# Claude Code Setup` block after the core
   sections (copy both from a fresh scaffold; each sources its helper from
   `${SCRIPT_DIR}` and calls `setup_mise` / `setup_claude`). Order matters: mise,
   then Claude Code, then your language blocks, then `# Codex CLI Setup` (move it
   above `# Claude Code Plugin Setup`), then the plugin block. A Node.js version
   change removes npm global CLIs, and this order reinstalls them.
6. **Plugin settings.** `.claude/settings.json` receives `extraKnownMarketplaces`
   and `enabledPlugins` (`context7` only; `serena` and `playwright` are no longer
   defaults) on the next container start through the refresh; nothing to do by
   hand. Plugins installed earlier stay installed.
7. **Rebuild the container** and verify `node --version`, `claude --version` and
   each runtime. Under `sudo`, mise shims are not on the path; run runtime tools
   as `vscode`.

If a project that is still on the old Dockerfile adds a language with
`--add-module`, setup warns that `Dockerfile.dev` has no mise runtime layer; the
runtime entries are still written to `mise.toml`.

## Runtime-helper provenance

To adopt eligible helpers in a project without a manifest:

```bash
bash /path/to/tarnished/setup.sh --create-manifest -y
# Optionally compare bytes against an available historical distribution.
bash /path/to/tarnished/setup.sh --create-manifest --from-version <ref> -y
```

Manifest upgrades only handle delivered `.devcontainer/scripts/*.sh` helpers other than `post.sh`; AI assets/settings use refresh instead. Plugins stage privately and do not replay post-copy hooks against your project. Version-2 manifests record successful installed or exact distribution matches. Fresh scaffolding records successful copies and rehashes after rendering. Bootstrap compares eligible staged candidates without walking the project to infer ownership.

Version-1 claims are untrusted: source/settings and unknown obsolete files are preserved and their claims dropped; only exact eligible distribution matches can be adopted. A ref name or old manifest hash alone is insufficient. Edited/deleted helpers retain their baseline, and upstream removals remain until explicitly pruned. Missing legacy helpers retain `deleted_paths` tombstones across bootstrap, upgrade and refresh. Restore an exact distribution copy to adopt such a path again. These conservative helper rules do not suppress replacement of currently distributed AI files.
