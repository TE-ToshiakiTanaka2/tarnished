# Setup reference

See the [README](../README.md) for first-time setup and everyday maintenance.

## AI agent selection

Tarnished keeps the implementation lifecycle in `.tarnished/workflows/` and
projects it into the entrypoints each agent reads: `.claude/` and `CLAUDE.md`
for Claude Code, and the shared `.agents/skills/` plus `AGENTS.md` for every
agent that loads `.agents` (Codex CLI and Antigravity CLI). The workflow shape is the same
whichever agent drives it.

Agents are identified by their CLI command name. `setup.sh --help` lists the
available agents under "Available Agents".

| Id | Agent | Installed |
| --- | --- | --- |
| `claude` | Claude Code | Always |
| `codex` | Codex CLI | With `--codex`, or when named as primary or reviewer |
| `agy` | Antigravity CLI | With `--agy`, or when named as primary or reviewer |

Choose two independent roles, plus any extra agents to install:

- `--primary <agent>` — the agent that drives the lifecycle (default `claude`).
- `--reviewer <agent|none>` — the configured external reviewer. It must
  differ from the primary. The default is the first other installed agent, or
  `none`.
- `--<agent>` (for example `--codex`, `--agy`) — install an optional agent. It is an
  install flag, not a role: it changes roles only through the default
  reviewer.

Naming an agent as primary or reviewer installs it. `--reviewer none` means
"no configured external reviewer": the profile records `Manual review`, and
`/review` resolves a reviewer by availability (an installed external review
CLI, then a fresh-context fallback). It does not forbid review.

Run the current checkout's script from your new project directory, or pass the
same options to the remote setup command in the [README](../README.md).

```bash
# Default: Claude Code primary, no configured reviewer
bash /path/to/tarnished/setup.sh

# Claude Code primary, Codex CLI reviewer (same as --codex)
bash /path/to/tarnished/setup.sh --primary claude --reviewer codex

# Codex CLI primary, Claude Code reviewer
bash /path/to/tarnished/setup.sh --primary codex --reviewer claude

# Codex CLI primary, no configured reviewer
bash /path/to/tarnished/setup.sh --primary codex --reviewer none

# Install Codex CLI side by side without a review role
bash /path/to/tarnished/setup.sh --codex --reviewer none

# Claude Code primary, Antigravity CLI reviewer (same as --agy)
bash /path/to/tarnished/setup.sh --primary claude --reviewer agy

# Antigravity CLI primary, Claude Code reviewer (same as --primary agy)
bash /path/to/tarnished/setup.sh --primary agy --reviewer claude

# Antigravity CLI primary, Codex CLI reviewer
bash /path/to/tarnished/setup.sh --primary agy --reviewer codex

# Codex CLI primary, Antigravity CLI reviewer
bash /path/to/tarnished/setup.sh --primary codex --reviewer agy
```

Every valid selection, with what it records in
`.tarnished/agent-profile.json` and the manifest's `scaffold_options`:

| Selection (primary, reviewer, installed) | Invocation | `ai_profile` | `primary_agent` | `review_agent` | `codex_enabled` |
| --- | --- | --- | --- | --- | --- |
| claude, none, {claude} | *(none)*, `--primary claude`, `--reviewer none` | `claude-main` | Claude Code | Manual review | `false` |
| claude, codex, {claude, codex} | `--codex`, `--reviewer codex` | `claude-main` | Claude Code | Codex CLI | `true` |
| claude, none, {claude, codex} | `--codex --reviewer none` | `claude-main` | Claude Code | Manual review | `true` |
| codex, claude, {claude, codex} | `--primary codex` | `codex-main` | Codex CLI | Claude Code | `true` |
| codex, none, {claude, codex} | `--primary codex --reviewer none` | `codex-main` | Codex CLI | Manual review | `true` |
| claude, agy, {claude, agy} | `--agy`, `--reviewer agy` | `claude-main` | Claude Code | Antigravity CLI | `false` |
| agy, claude, {claude, agy} | `--primary agy` | `claude-main` | Antigravity CLI | Claude Code | `false` |
| agy, none, {claude, agy} | `--primary agy --reviewer none` | `claude-main` | Antigravity CLI | Manual review | `false` |
| agy, codex, {claude, codex, agy} | `--primary agy --reviewer codex` | `claude-main` | Antigravity CLI | Codex CLI | `true` |
| codex, agy, {claude, codex, agy} | `--primary codex --reviewer agy` | `codex-main` | Codex CLI | Antigravity CLI | `true` |
| claude, codex, {claude, codex, agy} | `--codex --agy` | `claude-main` | Claude Code | Codex CLI | `true` |
| dual (legacy) | `--ai-profile dual` | `dual` | Claude Code + Codex CLI | Cross-agent review | `true` |

The profile and manifest also record `primary_agent_id`, `review_agent_id`
and `installed_agents` (dual records `claude`, `none` and both agents, and is
told apart by `ai_profile: "dual"`). These keys are optional: projects created
before they existed keep working unchanged.

An Antigravity CLI primary records `ai_profile: "claude-main"`: the frozen
legacy projection maps only a Codex primary to `codex-main`. Readers use the
identifier keys, which every `agy` selection carries.

### Legacy `--ai-profile`

`--ai-profile` still works and maps onto the same selections:

| Legacy option | Equivalent |
| --- | --- |
| `--ai-profile claude-main` | `--primary claude` |
| `--ai-profile codex-main` | `--primary codex` |
| `--ai-profile dual` | No equivalent. Both agents are installed, and whichever one the user is driving holds the primary role |

With `--ai-profile`, `--primary` / `--reviewer` are accepted only when they
restate what the profile implies, and `dual` combines with neither. `dual` is
not offered by the interactive prompt. `dual` stays Claude Code + Codex CLI:
`--ai-profile dual --agy` is rejected with `dual is a legacy profile for
Claude Code + Codex CLI and cannot install Antigravity CLI; use
--primary/--reviewer instead`.

### Generated files

- `.tarnished/agent-profile.json` — selected profile, agents and roles
- `.tarnished/workflows/` — shared lifecycle source; its `README.md` holds the
  role rule every agent uses to work out which role it holds
- `.tarnished/workflows/erd/` — agent-readable projection of the existing erd command assets
- `CLAUDE.md` — Claude Code entrypoint (always installed)
- `AGENTS.md` — shared agent guide, installed with any agent that reads `.agents`
- `.agents/skills/` — the `.agents` projection of `issue`, `design`,
  `implement`, `review`, `pr` and `flow`, shared by every agent that loads
  `.agents/skills`; per-agent details live in
  `.agents/skills/flow/references/execution-<id>.md`
- `.agents/mcp_config.json` — Antigravity CLI workspace MCP configuration
  (context7), installed only with `agy`
- `.tarnished/review-agy.json` — Antigravity CLI external-review model and
  reasoning effort, installed only with `agy`

### Codex CLI

Codex users can invoke the shared lifecycle with `$issue`, `$design`,
`$implement`, `$review`, `$pr`, and `$flow` (see
`.agents/skills/flow/references/execution-codex.md`). Plain `issue` prompts
and natural-language mentions of Claude-style `/issue` are treated as aliases
for the same workflow. Codex's slash-command namespace remains reserved for
Codex built-ins, so `$issue` is the native skill invocation. If your
devcontainer already provides isolation and you want the same hands-off
behavior as Claude Code's `--dangerously-skip-permissions`, launch Codex
explicitly with:

```bash
codex --dangerously-bypass-approvals-and-sandbox
```

The default generated `.codex/config.toml` remains `workspace-write` +
`on-request` so projects do not silently disable approvals.

### Antigravity CLI

Google's Antigravity CLI (`agy`) reads the same shared `.agents/skills/` and
`AGENTS.md` as Codex CLI. Its own project files are
`.agents/mcp_config.json` (the context7 MCP server) and
`.tarnished/review-agy.json`. Tarnished ships no `GEMINI.md`,
`.agents/rules/`, `.agents/workflows/` or `.agents/agents/`. There is one
repository-level `agy` setting: the external-review model and reasoning
effort in `.tarnished/review-agy.json` (shipped: Gemini Neon at high effort),
used for review runs only. The interactive model, reasoning effort and
permissions stay in your own `~/.gemini/antigravity-cli/settings.json`.

**Installation.** `setup_agy` (`.devcontainer/scripts/setup_agy.sh`, the
`# Antigravity CLI Setup` block of `post.sh`) runs the official installer as
`vscode` on post-create, into `~/.local/bin/agy`, without `sudo`. It skips
when `agy` is already present, bounds the installer with `timeout` (600 s),
and on any failure prints `[WARN]` with a manual hint and lets `post.sh`
continue:

```bash
curl -fsSL https://antigravity.google/cli/install.sh | bash
```

- `AGY_INSTALLER_URL` overrides the installer source (a mirror, or a
  `file://` copy). There is no version pin: the installer takes the latest
  release and the CLI updates itself.
- The devcontainer adds `~/.local/bin` to `PATH` through `remoteEnv`; open a
  new terminal after the first install.
- `setup_agy` never runs `agy`. The official installer, however, ends with
  `agy install`, which configures shell PATH/aliases and creates CLI state
  under `~/.gemini/`. That is the installer's own side effect; Tarnished
  writes nothing there.

**Sign-in.** Nothing is automated or persisted:

- Run `agy` once and sign in with your Google account. In a container, open
  the printed URL and paste the code back.
- Or use a Gemini API key: `export GEMINI_API_KEY=<key>` and set
  `"modelProvider": "gemini"` in `~/.gemini/antigravity-cli/settings.json`.
- `~/.local/bin/agy` and `~/.gemini` live in the container without a volume,
  so a rebuild reinstalls `agy` and requires a new sign-in.

**Lifecycle.** In an `agy` session the skills are slash commands: `/issue`,
`/design`, `/implement`, `/review`, `/pr` and `/flow` (see
`.agents/skills/flow/references/execution-agy.md`). Run `/skills reload` if
one is missing. If your devcontainer already provides isolation, the parity
of Claude Code's `--dangerously-skip-permissions` is:

```bash
agy --dangerously-skip-permissions
```

Never make it the project default.

**Reviewer.** As the external reviewer (`--reviewer agy`, or `/review --agy`),
`agy` is run by `.claude/scripts/review-agy.sh`. The runner checks
availability first (`agy models` signed in, else `GEMINI_API_KEY`), sends the
review prompt as one stream-json message, and passes a session-only policy
that denies file writes, commands, MCP tools and web access, on top of your
saved rules. It passes `--model` and `--effort` only from
`.tarnished/review-agy.json` in the reviewed worktree (see below). A review
counts only when agy exits 0 with exactly one `init` event in
`request-review` permission mode (whose `init.model` equals the requested
model, when one was requested) and
exactly one `SUCCESS` result containing a complete verdict line
(`Overall: APPROVE`, `REQUEST_CHANGES` or `COMMENT`, one value), and nothing
changed inside the reviewed worktree or its git directories: the runner
compares a git fingerprint and scans for any file or directory there whose
status-change time is newer than the start of the run. Anything else is a
failed run and is never saved as a review. The runner detects any change
inside the reviewed worktree and its git directories; effects outside them
(other paths, network) are prevented only by `agy`'s own permission rules,
which are unverified (checklist M7).

**Review model and effort.** `.tarnished/review-agy.json` holds `model` (an
id listed by `agy models`) and `effort` (`none`, `low`, `medium`, `high`,
`xhigh` or `max`); a `$comment` key carries guidance. The runner reads the
copy in the reviewed worktree, so the file must be committed, and a branch
that changes it is reviewed with, and attributed to, its own value. The
values are validated as plain tokens before they become arguments; an
invalid file, a value `agy` rejects, or an `init.model` that differs from the
requested model is a failed run (exit 4), never a fallback to another model.
The artifact records `Antigravity CLI (model: <model>, reasoning effort:
<effort>)` from the runner's meta file. The model is confirmed by
`init.model`; the effort is what was requested (when the model id names an
effort, the two must agree). Interactive `agy` sessions never read the file,
and nothing is written under `~/.gemini`.

- *Unset a value*: set it to `null`. Nothing is passed for it and agy's own
  setting applies, recorded as `<label> (configured)` or `default` for the
  model and `inherited` for the effort. Without the file the runner behaves
  the same way for both values.
- *Change it per branch*: edit the file on the branch and commit it.
- *Project root*: like `.codex/config.toml`, the file is refresh-managed in
  an `agy` project, so container-start refresh replaces an edited copy with
  the distributed one after a backup. For a lasting project value use a
  custom catalog (`use_default_managed_paths: false`; see
  `docs/maintenance.md`).
- *API key*: whether the shipped model id is accepted on the API-key path
  (`modelProvider: "gemini"`) is unverified. If `agy` rejects it, the run
  fails with exit 4; set `model` to `null` to use the provider default.

**Verification status.** `agy` is closed-source and self-updating. Its flags
were checked against `agy --help` of version 1.5.27, but no signed-in run was
possible while this flavor was implemented. #339 ran the reviewer against a
signed-in CLI (`agy` 1.6.1, account sign-in): the probe and one-line
stream-json reviews with and without `.tarnished/review-agy.json` succeeded,
and an invalid or unknown model failed with exit 4 (the evidence is in the
#339 pull request). Only the items marked below were exercised; every other
item is still **unverified**. If a
documented behaviour does not hold, the reviewer reports a failed run rather
than a review. The runner detects any change inside the reviewed worktree and
its git directories; effects outside them (other paths, network) are
prevented only by `agy`'s own permission rules, which are unverified
(checklist M7). Update this note when the items are run.

| Item | Check | Status |
| --- | --- | --- |
| M1 | Sign-in inside a container (URL + pasted code); sign-in required again after a rebuild | unverified |
| M2 | `agy models` output and exit code signed in and signed out (the probe) | signed in: verified (#339); signed out: unverified |
| M3 | A one-line stream-json prompt yields exactly one `SUCCESS` `result` event and exits 0 | verified (#339) |
| M4 | A prompt of at least 300 KB over stream-json | unverified |
| M5 | `context7` is loaded from the workspace `.agents/mcp_config.json` | unverified |
| M6 | The six lifecycle skills are discoverable in a project without Codex, and `/review` is not shadowed | unverified |
| M7 | The session deny rules hold, including against a saved `agentMode: "auto"` and allow rule | unverified |
| M8 | A saved deny rule still applies with the session `permissions` object | unverified |
| M9 | A never-opened worktree does not block on a trust prompt (or fails within the timeout) | unverified |
| M10 | A long review never ends in `WAITING` | unverified |
| M11 | The API-key path (signed out, valid `GEMINI_API_KEY`) succeeds and leaves saved settings untouched | unverified |
| M12 | Installer side effects on `~/.bashrc` / `~/.profile`; `agy` on PATH in a new terminal through `remoteEnv` | unverified |

## Runtime versions (`mise.toml`)

A generated project installs software in three layers, and a plain
`docker build` of `docker/Dockerfile.dev` produces the same environment as
VS Code or Zed. No devcontainer `features` are used.

| Layer | Declared in | Installed by | When |
| --- | --- | --- | --- |
| OS packages (git, gh, mise, build tools, `postgresql-client`, `default-mysql-client`, TeX Live, Godot GUI/audio/.NET libraries) | `docker/Dockerfile.dev` | `apt-get` as root | image build |
| Language runtimes (node, python, uv, pnpm, rust, go, deno, godot, dotnet, gdtoolkit) | `mise.toml` | `mise install` as `vscode` | image build, and again on post-create |
| Claude Code, Codex CLI, Claude Code plugins | `.devcontainer/scripts/setup_*.sh`, `.claude/settings.json` | `npm install -g` / `claude plugin install` as `vscode` | post-create (`post.sh`) |
| Antigravity CLI | `.devcontainer/scripts/setup_agy.sh` | official installer into `~/.local/bin` as `vscode` | post-create (`post.sh`) |

`mise.toml` is developer-owned: core ships it with `node = "22"`, each language
plugin adds its own entries (`python` + `uv`, `pnpm`, `rust`, `go`, `deno`, `godot` + `dotnet` + `gdtoolkit`), and
neither `setup.sh --upgrade` nor `--add-module` ever changes an entry you edited.

To change a version:

1. Edit the entry in `mise.toml` (for example `node = "24"`).
2. Run `mise install` in the container, or rebuild it. `post.sh` also runs
   `mise install` on post-create, so a pulled `mise.toml` change converges
   without a rebuild.
3. After a Node.js bump, run `bash .devcontainer/scripts/post.sh` once: npm
   global packages belong to one Node version, so the Claude Code and Codex CLI
   are reinstalled by their `post.sh` blocks (which run after the mise block).

Notes:

- mise also reads a `.tool-versions` file if you add one (asdf users), but
  Tarnished only generates `mise.toml`.
- `[env]` values in `mise.toml` (for example the Python `UV_*` settings) apply to
  processes started through mise shims or an activated shell, not to a process
  that is exec'd by absolute path, such as an editor extension launching the
  interpreter directly.
- `npm install -g` writes into the active Node's own directory under
  `~/.local/share/mise`, which the `vscode` user owns, so no step needs `sudo`.
  mise shims are not visible under `sudo`.
- Pin the AI CLIs without editing the managed helpers by setting
  `CLAUDE_CODE_NPM_PACKAGE` / `CODEX_NPM_PACKAGE` (for example
  `@anthropic-ai/claude-code@2.1.300`) in `containerEnv`.
- Claude Code plugins are declared in `.claude/settings.json`
  (`extraKnownMarketplaces`, `enabledPlugins`); only `context7` is enabled by
  default. `setup_plugins.sh` installs enabled plugins that are not installed
  yet after you have logged in to Claude Code. To opt out per developer, set the
  plugin to `false` in `.claude/settings.local.json`. The fallback's
  `claude plugin install --scope project` writes to `.claude/settings.json`,
  which `refresh-assets.sh` manages, so a re-serialised file may be backed up
  and replaced on the next container start (same as the previous `-s project`
  behaviour).
- Add a package to the image (for example another apt tool) in
  `docker/Dockerfile.dev` above the `SHELL` line; generated plugin blocks use the
  same spot.
- A CI workflow (`.github/workflows/scaffold-build.yml`) scaffolds and builds
  every language and service flavor except `latex` on amd64 (godot included).

## Monorepo support

`setup.sh` also supports monorepo layouts where multiple sub-projects live in
one repository, each with its own language scaffold but sharing the
`.devcontainer/`, `.claude/`, and `docker-compose.yml` at the root. A central
`modules.json` registry tracks the modules.

```bash
# One-shot interactive monorepo init
mkdir my-monorepo && cd my-monorepo
curl -fsSL https://raw.githubusercontent.com/TE-ToshiakiTanaka2/tarnished/develop/setup.sh | bash
# Answer "y" to the "Monorepo configuration?" prompt, then enter modules in
# the dialogue loop. Empty module name finishes.

# Or non-interactively (use --postgresql or --mysql for the DB service)
curl -fsSL https://raw.githubusercontent.com/TE-ToshiakiTanaka2/tarnished/develop/setup.sh | bash -s -- \
  --monorepo \
  --module backend:python \
  --module frontend:node \
  --postgresql -y

# Same shape with MySQL instead:
curl -fsSL https://raw.githubusercontent.com/TE-ToshiakiTanaka2/tarnished/develop/setup.sh | bash -s -- \
  --monorepo \
  --module backend:python \
  --module frontend:node \
  --mysql -y

# Add a module to an existing monorepo (auto-detected via modules.json,
# or explicit via --add-module):
curl -fsSL https://raw.githubusercontent.com/TE-ToshiakiTanaka2/tarnished/develop/setup.sh | bash -s -- --add-module worker --lang python -y
```

Resulting layout:

```
my-monorepo/
├── .devcontainer/        # shared (one devcontainer for the whole monorepo)
├── .claude/              # shared
├── docker/Dockerfile.dev # shared (OS packages and the mise runtime layer)
├── mise.toml             # shared, union of all module-language runtimes
├── docker-compose.yml    # shared; service names use <project>-<svc>
├── CLAUDE.md             # project-wide
├── modules.json          # registry: { "version": 1, "modules": [...] }
├── backend/              # module — own pyproject.toml, src/backend/, tests/
│   └── CLAUDE.md
└── frontend/             # module — own package.json, biome.json, src/, tests/
    └── CLAUDE.md
```

Each language plugin's per-module hook generates the language-idiomatic
scaffold inside the module directory; the shared root `mise.toml` contains the
union of every module's language runtimes. Subsequent `setup.sh --add-module`
invocations are idempotent against the shared root files (marker-guarded
blocks, and `mise.toml` entries are only added, never changed); run
`mise install` in the container afterwards to install a newly added runtime.

## Godot (GDScript + C#)

`--lang godot` (or `--module <name>:godot` in a monorepo) scaffolds the tooling
for a Godot 4 .NET project. It is tooling only: it never creates
`project.godot`, `export_presets.cfg` or `addons/`. Create the project in the
Godot editor (or by hand) and add [GUT](https://github.com/bitwes/Gut) under
`addons/gut` if you want unit tests.

```bash
./setup.sh --lang godot
GODOT_GUI=true ./setup.sh --lang godot -y   # WSL2: also run the editor GUI
```

What is generated:

- `mise.toml` entries: `godot` (the .NET editor build), `dotnet` (10.0 SDK),
  `uv` and `gdtoolkit` (`gdlint` / `gdformat`, installed with its own private
  Python, so the python flavor is not needed), plus `DOTNET_CLI_TELEMETRY_OPTOUT`
  and `DOTNET_NOLOGO`.
- A `godot` OS-package block in `docker/Dockerfile.dev`: X11, Wayland, Mesa,
  Vulkan, audio, fontconfig and .NET prerequisite libraries, `netcat-openbsd`
  (Zed's GDScript language server) and `unzip`.
- Per module: `gdlintrc` and `.editorconfig` (GDScript tabs, C# spaces). Shared:
  Claude hooks (`gdformat` for `*.gd`, `dotnet format whitespace` for `*.cs`),
  `.claude/rules/godot.md`, VS Code and Zed settings, a `.gitignore` block
  (`.godot/`, `.mono/`, `build/`, `export/`, ...), and a `# Godot Engine Setup`
  block in `post.sh` that reports the Godot and .NET versions and the GUI mode.
- `.github/workflows/godot-quality-check.yml` and `docker-compose.godot-gui.yml`.

Why `godot` is aliased: the mise registry shorthand `godot` only installs the
standard (non-.NET) build. The scaffold writes `[tool_alias] godot =
"github:godotengine/godot"` next to a `tools.godot` entry with an
`asset_pattern` for the `_mono_` Linux asset. The alias is written only
together with a new `tools.godot`, so a `godot` entry you already have is never
retargeted. `dotnet format <project>.csproj` runs the full C# style pass that the
hook (whitespace only) skips.

### Bumping Godot and export templates

Edit `tools.godot.version` in `mise.toml` and run `mise install`. Export
templates are version specific and live in the container home
(`~/.local/share/godot/export_templates/<version>/`), so **re-download them after
a bump** and after a container rebuild (add a volume to keep them). With
`tag=$(mise current godot)` and `ver=$(godot --headless --version | tail -n 1 | sed -E 's/\.(official|custom_build)(\..*)?$//')`:

```bash
tpz="Godot_v${tag}_mono_export_templates.tpz"
base="https://github.com/godotengine/godot/releases/download/${tag}"
curl -fLO "${base}/${tpz}" && curl -fLO "${base}/SHA512-SUMS.txt"
awk -v f="$tpz" '{ n = $2; sub(/^\*/, "", n) } n == f { print $1 "  " n }' SHA512-SUMS.txt \
    | sha512sum -c -
unzip -q "$tpz" -d /tmp/godot-templates
mkdir -p ~/.local/share/godot/export_templates/"$ver"
mv /tmp/godot-templates/templates/* ~/.local/share/godot/export_templates/"$ver"/
```

### WSLg GUI (opt-in)

The container is headless by default. On Windows 11 + WSL2 with Docker Engine
inside the distro you can run `godot -e` in the container through WSLg:

- Setup asks "Enable the Godot GUI editor through WSLg?" (default `y` only when
  the setup host has `/mnt/wslg` and `/dev/dxg`). `-y`, runs without a terminal
  and `--upgrade` never ask. Set `GODOT_GUI=true` (or `false`) to decide without
  a prompt.
- Enabling adds `"../docker-compose.godot-gui.yml"` to `dockerComposeFile` in
  `.devcontainer/devcontainer.json`. The overlay file is always copied to the
  project root and does nothing until it is listed, so a teammate can opt in
  with that one-line edit. It is a separate Compose file (not merged into
  `docker-compose.yml`) because it mounts `/dev/dxg`, which Docker refuses to
  start without.
- **To turn it off** (a teammate on macOS or Linux, or a host without WSLg),
  remove the entry from `dockerComposeFile` and rebuild the container.
- Rendering: WSLg exposes the GPU to OpenGL through Mesa's `d3d12` driver, so run
  `godot -e --rendering-driver opengl3` (Compatibility renderer). Vulkan runs on
  the CPU (lavapipe) on Debian trixie, which makes Forward+ slow.
- Docker Desktop uses different WSLg paths (untested): override
  `WSLG_X11_DIR`, `WSLG_DIR` and `WSL_LIB_DIR` in the environment.

### CI behavior

`godot-quality-check.yml` installs the pinned tools from `mise.toml` with
`jdx/mise-action` and runs three jobs: gdlint and `gdformat --check`; `dotnet
build` (when a `.csproj` exists) followed by headless GUT; and a headless export
of every preset that sets `export_path` into `build/ci-export/`. Each job prints a
`::notice::` and succeeds when its input is missing: no `*.gd` files, no
`project.godot`, no `addons/gut`, no `test/` or `tests/` directory (and no
`.gutconfig.json`), no `export_presets.cfg`, or a preset without `export_path`.

## Zed editor support

Pass `--zed` (or answer "y" to the "Enable Zed editor support?" prompt) to
add [Zed](https://zed.dev) support alongside the VS Code setup. This adds:

- `customizations.zed.extensions` in the generated `.devcontainer/devcontainer.json`
  — `customizations.vscode` is always kept, so the project opens in either
  editor
- `.zed/settings.json`, seeded by the core template and merged with
  per-language LSP/formatter settings for each selected language

```bash
./setup.sh --lang rust --zed
```

To open the generated project in Zed:

1. `zed .`
2. Accept the "Open in Container" prompt (or run "Project: Open Remote" from
   the command palette)

Requires Docker or Podman on `PATH`. If you use Podman, set `"use_podman": true`
in Zed's own user `settings.json` — this is a Zed user setting, not a key in
the generated `devcontainer.json`.

Caveats:

- **No automatic rebuild.** Zed does not rebuild or reload the container when
  `devcontainer.json` changes; stop the container and reopen after editing
  it.
- **Do not run VS Code and Zed on the same project at the same time.** The
  two editors derive different Compose project names while
  `docker-compose.yml` pins `container_name`, so the second editor to start
  collides with the first.
- **`forwardPorts` is ignored by Zed.** No generated file sets it today, so
  this only matters if you add the key by hand later.
- Extensions declared under `customizations.zed.extensions` are also
  installed into your local Zed, not just the container.

`.zed/settings.json` is developer-owned: it is not an AI asset, so it is
never touched by `refresh-assets.sh` or `setup.sh --upgrade`.
