# Lab

Keep the same Docker Compose stacks running consistently across multiple machines.

Lab is a small Bash CLI that runs locally on each host, against that host's own Docker daemon. All hosts share one Git repository holding the same Lab manager and base Compose files, while defining their own:

- enabled stacks;
- host-specific Compose overrides;
- storage and mount configuration.

Different hosts may use different stack lists while sharing the same repository.

The current host is identified with:

```bash
hostname -s
```

See [CHANGELOG.md](CHANGELOG.md) for release history.

## Repository structure

```text
<lab-root>/
├── bin/
│   ├── lab           # entrypoint
│   └── lab.d/        # internal modules, not touched directly
│
├── hosts/
│   ├── host-a/
│   │   ├── host-a.conf
│   │   └── overrides/
│   │       └── <stack>.yaml
│   └── host-b/
│       ├── host-b.conf
│       └── overrides/
│           └── <stack>.yaml
│
├── services/
│   ├── .env
│   └── <stack>/
│       ├── .env
│       └── docker-compose.<stack>.yaml
│
├── config/
├── data/
├── secrets/
├── README.md
├── CHANGELOG.md
├── LICENSE
└── .gitignore
```

## Requirements

- Bash 4.4 or newer
- Docker
- Docker Compose plugin
- `flock`

Verify Compose is available:

```bash
docker compose version
```

## Installation

Clone the repository:

```bash
git clone <repo-url> lab
cd lab
```

Make the entrypoint executable:

```bash
chmod +x bin/lab
```

Then make `lab` available as a command by adding `bin/` to your shell's `PATH` — append a line to `~/.bashrc` (use `~/.zshrc` if you're on Zsh):

```bash
echo 'export PATH="$HOME/lab/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc
```

Adjust the path if you cloned Lab somewhere other than `~/lab`.

Once `lab` is on your `PATH`:

```bash
lab init
```

## Using Lab for your own setup

This repository distributes the Lab tool only. Your own stacks and host configuration (`services/`, `hosts/`) belong in a repository of your own, normally private, that starts as a clone of this one. That is why `.gitignore` excludes secrets, data and `.env` files but leaves `services/` and `hosts/` trackable.

Set it up once:

```bash
git clone https://github.com/harvasyuk/lab.git lab
cd lab
git remote rename origin upstream             # this repository: Lab updates
git remote add origin <your-private-repo-url>  # your repository: your config
lab init
git add services hosts
git commit -m "Add my stacks and hosts"
git push -u origin master
```

On every other host, clone **your** repository and add `upstream` the same way:

```bash
git clone <your-private-repo-url> lab
cd lab
git remote add upstream https://github.com/harvasyuk/lab.git
```

To take a new Lab version, merge it into your repository on one machine, then pull on the hosts:

```bash
git pull upstream master   # brings in bin/, README.md, CHANGELOG.md changes
git push                   # publish to your repository
# on each host:
git pull
```

Upstream changes only `bin/` and the documentation, and your repository adds `services/` and `hosts/`, so these merges do not conflict as long as you don't edit Lab's own files. `lab validate` warns when `services/` or `hosts/` are not committed, or have uncommitted changes.

## Lab root

`bin/lab` determines the repository root relative to its own location:

```bash
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_DIR="$(dirname "$SCRIPT_DIR")"
export LAB_DIR
```

The repository can therefore live at any path.

Compose environment files may use `LAB_DIR`, for example:

```env
CONFIG_LOCATION=${LAB_DIR}/config
```

## Host configuration

Each host keeps its configuration under:

```text
hosts/<hostname>/<hostname>.conf
```

Lab selects it automatically:

```bash
HOST="${LAB_HOST:-$(hostname -s)}"
HOST_CONFIG="$LAB_DIR/hosts/$HOST/${HOST}.conf"
```

Set `LAB_HOST` when a machine's hostname differs from its directory under `hosts/`.

A host config defines the stacks enabled on that machine:

```bash
STACKS=(
    utils
    core
    media
)
```

`STACKS` also defines ordering:

- start/restart/update: top to bottom;
- stop/down: reverse order.

Only stacks listed in `STACKS` can be started, restarted, rebuilt or updated on that host, even though `services/` holds the stacks of every host. Stopping or removing an unlisted stack is allowed, which is how you retire one: remove it from `STACKS`, then `lab down <stack>`.

To manage every stack found under `services/` instead of a fixed list, set `LAB_DYNAMIC=true` in the host config.

Different hosts may use different stack lists while sharing the same repository.

## Docker Compose stacks

Each stack lives under:

```text
services/<stack>/
```

Lab looks for a Compose file in this order, using the first match:

```text
docker-compose.<stack>.yaml
compose.<stack>.yaml
compose.yaml
docker-compose.yaml
```

Examples:

```bash
lab start media
lab stop utils
lab restart core
lab down media
```

When an all-stack operation encounters a failure, Lab records it, continues with the remaining stacks, reports a summary at the end and exits with code 3 (some stacks failed) or 1 (all failed).

## Host-specific overrides

Base Compose files should contain configuration shared by all hosts. Host-specific differences belong in:

```text
hosts/<hostname>/overrides/<stack>.yaml
```

When an override exists, Lab automatically combines it with the base Compose file:

```bash
docker compose \
    -f services/<stack>/docker-compose.<stack>.yaml \
    -f hosts/<hostname>/overrides/<stack>.yaml \
    ...
```

Overrides are **stack-based**, not container-based — if Samba is a service inside the `utils` stack, its override belongs in `hosts/<hostname>/overrides/utils.yaml`, not a Samba-specific file.

### Example: per-host Samba shares

One host might expose two shares:

```yaml
services:
  samba:
    environment:
      - SAMBA_VOLUME_CONFIG_data=[data]; path=/data; valid users = ${SAMBA_USER}; guest ok = no; read only = no
      - SAMBA_VOLUME_CONFIG_media=[media]; path=/media; valid users = ${SAMBA_USER}; guest ok = no; read only = no
    volumes:
      - ${DATA_LOCATION}:/data
      - ${MEDIA_LOCATION}:/media
```

while another exposes only one share under a different SMB name:

```yaml
services:
  samba:
    environment:
      - SAMBA_VOLUME_CONFIG_data=[data-node]; path=/data; valid users = ${SAMBA_USER}; guest ok = no; read only = no
    volumes:
      - ${DATA_LOCATION}:/data
```

This avoids maintaining separate copies of the same Compose stack per host.

## Environment files

Lab supports two optional environment files: a common one (`services/.env`) and a stack-local one (`services/<stack>/.env`). Neither is required — Compose runs fine with either, both, or neither present. When both exist, Compose receives them in this order:

```text
services/.env
services/<stack>/.env
```

The stack-local file overrides common values with the same name. Environment files are passed to Compose with `--env-file`; they are never sourced into the Lab shell itself.

## Initialization

`lab init` creates the base project structure for the current host without overwriting existing files. It creates, when missing:

```text
config/
data/
secrets/
services/
hosts/<hostname>/
hosts/<hostname>/<hostname>.conf
services/example/
services/example/docker-compose.example.yaml
services/.env
services/example/.env
```

The generated host config enables the example stack:

```bash
STACKS=(
    example
)
```

The common `.env` is initialized with the current user's IDs and detected timezone:

```env
TZ=<detected-timezone>
PUID=<current-user-id>
PGID=<current-group-id>
```

The example stack also demonstrates common and stack-local environment interpolation. After initialization:

```bash
lab config example
lab start example
lab status example
```

`hello-world` exits after completing successfully, so seeing the example container in an exited state is expected.

## Configuration and validation

Show the fully resolved Compose configuration for a stack (common env, stack-local env, base Compose file, and host override, if present):

```bash
lab config <stack>
```

Validate the current Lab configuration — checks configured stacks and their effective Compose configuration without starting or stopping containers:

```bash
lab validate
```

Show the Lab version:

```bash
lab version
```

## Usage

```bash
lab help
```

Global options can appear anywhere on the command line:

- `-y`, `--yes`: answer "yes" to confirmations. Required for `prune` and `update --prune` when Lab is not run from a terminal (cron, SSH commands, other programs); without it those commands exit with code 6 instead of silently skipping.
- `--no-color`: no coloured output. Colour is also off when stderr is not a terminal or `NO_COLOR` is set.

### Stack operations

Leave out the stack to act on every stack in `STACKS`.

```bash
lab start   [stack [service...]] [--wait]
lab stop    [stack [service...]]
lab restart [stack [service...]]
lab down    [stack]
lab rebuild [stack] [--wait]
lab update  [stack [service...]] [--prune] [--wait]
lab status  [stack]
```

| Command | Compose | Notes |
| --- | --- | --- |
| `start` | `up -d --remove-orphans` | Creates and starts containers, recreates those whose Compose, env or override changed, and removes containers of services deleted from the Compose file. Running it twice changes nothing the second time. |
| `stop` | `stop` | Stops containers and keeps them. |
| `restart` | `restart` | Fast, no recreation, does **not** pick up file changes. |
| `down` | `down --remove-orphans` | Stops and removes containers and networks. Volumes are kept. |
| `rebuild` | `down`, then `up -d` | Full recreation. Rarely needed, since `start` already applies changes; use it for network changes or a stuck stack. |
| `update` | `pull`, then `up -d` | With no stack, pulls **every** stack first and only then applies them, so a stack that provides DNS (such as Pi-hole) restarting can't break the remaining pulls. `--prune` removes all unused images afterwards. |

`--wait` makes `start`, `rebuild` and `update` wait until services are running (and healthy, where they define a healthcheck), up to `LAB_WAIT_TIMEOUT` seconds (default 120). Don't use it for stacks with one-shot containers that exit on purpose.

Service names are Compose service names, for example `lab restart media radarr`. `down` and `rebuild` work on whole stacks only.

### Container operations

```bash
lab start -c <container>
lab stop -c <container>
lab restart -c <container>
```

`-c` takes a Docker container name or ID and only accepts containers that belong to one of Lab's stacks. Prefer service targets (`lab restart <stack> <service>`), which go through Compose.

### Logs

```bash
lab logs <stack> [service] [-f] [--tail N]
lab logs -c <container> [-f] [--tail N]
```

The default is the last 200 lines.

### Prune

```bash
lab prune
lab prune --volumes
```

System-wide pruning removes stopped containers, unused networks, unused images, and unused build cache, and always requires confirmation (or `--yes`). Add `--volumes` (or `-v`) to also remove unused volumes — this is a real data-loss risk for volumes belonging to stacks that are currently stopped, so use it deliberately.

### Output and exit codes

Lab writes command output (status tables, `config`, logs) to stdout and its own progress messages, warnings and errors to stderr, so `lab config media > media.yaml` contains only the configuration.

| Code | Meaning |
| --- | --- |
| 0 | Success |
| 1 | Failed |
| 2 | Usage error (unknown command, stack or option) |
| 3 | Partial failure: some stacks failed |
| 4 | Another Lab operation holds the lock |
| 5 | Invalid configuration |
| 6 | Confirmation required: re-run with `--yes` |
| 7 | Docker or Docker Compose unavailable |

### Environment variables

| Variable | Default | Purpose |
| --- | --- | --- |
| `LAB_HOST` | `hostname -s` | Which `hosts/<name>/` configuration to use |
| `LAB_LOCK_FILE` | `<lab-root>/.lab.lock` | Lock that keeps two Lab operations from overlapping |
| `LAB_LOCK_TIMEOUT` | `0` | Seconds to wait for a running operation instead of exiting with code 4 |
| `LAB_WAIT_TIMEOUT` | `120` | Seconds `--wait` waits for services |
| `NO_COLOR` | unset | Any value disables colour |

## Git workflow

Your own repository (see [Using Lab for your own setup](#using-lab-for-your-own-setup)) is the source of truth for your Compose stacks, host stack lists, and host-specific overrides. Typical workflow:

```text
edit
  ↓
git commit
  ↓
git push
  ↓
git pull on other hosts
  ↓
lab start (applies the changes)
```

Lab does not wrap or automate Git operations.

## Secrets and persistent data

Persistent runtime directories normally stay outside Git:

```text
config/
data/
secrets/
```

- `config/` — each container's configuration files.
- `data/` — each container's data. Kept separate from `config/` since this can include large or personal content, like media libraries or photos.
- `secrets/` — sensitive values such as passwords or API keys.

Sensitive environment files should also be ignored. At minimum:

```gitignore
config/
data/
secrets/
.env
**/.env
```

⚠️ The pattern above ignores every `.env` file, including `services/.env`. If you're relying on that file to sync common, non-sensitive values (like `TZ`, `PUID`, `PGID`) across hosts, a blanket ignore defeats the purpose — that file won't reach the other hosts at all. Either commit `services/.env` explicitly (add `!services/.env` after the ignore line) or drop `.env`/`**/.env` from `.gitignore` entirely and keep secrets out of `.env` files altogether, using `secrets/` for anything sensitive instead.

File-backed Docker secrets can remain file-backed; there's no need to replace them with plain environment variables.

## Design

Lab follows a few simple rules:

1. One repository is shared across Docker hosts.
2. Base Compose files contain common configuration.
3. `STACKS` defines what runs on each host.
4. Host overrides contain machine-specific Compose differences.
5. Shared Compose files are not manually edited differently on individual hosts.
6. Secrets and persistent runtime data stay outside Git.
7. The Lab manager itself stays identical across hosts.

## License

[MIT](LICENSE) — use, modify, and redistribute freely.