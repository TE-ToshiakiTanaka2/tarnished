# Setup reference

See the [README](../README.md) for first-time setup and everyday maintenance.

## AI agent selection

Tarnished keeps the implementation lifecycle in `.tarnished/workflows/` and
projects it into the entrypoints each agent reads: `.claude/` and `CLAUDE.md`
for Claude Code, and the shared `.agents/skills/` plus `AGENTS.md` for every
agent that loads `.agents` (today Codex CLI). The workflow shape is the same
whichever agent drives it.

Agents are identified by their CLI command name. `setup.sh --help` lists the
available agents under "Available Agents".

| Id | Agent | Installed |
| --- | --- | --- |
| `claude` | Claude Code | Always |
| `codex` | Codex CLI | With `--codex`, or when named as primary or reviewer |

Choose two independent roles, plus any extra agents to install:

- `--primary <agent>` — the agent that drives the lifecycle (default `claude`).
- `--reviewer <agent|none>` — the configured external reviewer. It must
  differ from the primary. The default is the first other installed agent, or
  `none`.
- `--<agent>` (for example `--codex`) — install an optional agent. It is an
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
| dual (legacy) | `--ai-profile dual` | `dual` | Claude Code + Codex CLI | Cross-agent review | `true` |

The profile and manifest also record `primary_agent_id`, `review_agent_id`
and `installed_agents` (dual records `claude`, `none` and both agents, and is
told apart by `ai_profile: "dual"`). These keys are optional: projects created
before they existed keep working unchanged.

### Legacy `--ai-profile`

`--ai-profile` still works and maps onto the same selections:

| Legacy option | Equivalent |
| --- | --- |
| `--ai-profile claude-main` | `--primary claude` |
| `--ai-profile codex-main` | `--primary codex` |
| `--ai-profile dual` | No equivalent. Both agents are installed, and whichever one the user is driving holds the primary role |

With `--ai-profile`, `--primary` / `--reviewer` are accepted only when they
restate what the profile implies, and `dual` combines with neither. `dual` is
not offered by the interactive prompt.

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

## Runtime versions (`mise.toml`)

A generated project installs software in three layers, and a plain
`docker build` of `docker/Dockerfile.dev` produces the same environment as
VS Code or Zed. No devcontainer `features` are used.

| Layer | Declared in | Installed by | When |
| --- | --- | --- | --- |
| OS packages (git, gh, mise, build tools, `postgresql-client`, `default-mysql-client`, TeX Live, Godot GUI/audio/.NET libraries) | `docker/Dockerfile.dev` | `apt-get` as root | image build |
| Language runtimes (node, python, uv, pnpm, rust, go, deno, godot, dotnet, gdtoolkit) | `mise.toml` | `mise install` as `vscode` | image build, and again on post-create |
| Claude Code, Codex CLI, Claude Code plugins | `.devcontainer/scripts/setup_*.sh`, `.claude/settings.json` | `npm install -g` / `claude plugin install` as `vscode` | post-create (`post.sh`) |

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
