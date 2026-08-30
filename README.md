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

- Bash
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
HOST="$(hostname -s)"
HOST_CONFIG="$LAB_DIR/hosts/$HOST/${HOST}.conf"
```

A host config defines the stacks enabled on that machine:

```bash
STACKS=(
    utils
    core
    media
)
```

`STACKS` also defines ordering:

- start/update: top to bottom;
- stop: reverse order.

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
lab rebuild media
```

When an all-stack operation encounters a failure, Lab records it, continues with the remaining stacks, and reports a summary at the end.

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

### Stack operations

```bash
lab start
lab start <stack>

lab stop
lab stop <stack>

lab restart
lab restart <stack>

lab rebuild
lab rebuild <stack>

lab update
lab update <stack>
lab update --prune
lab update <stack> --prune

lab status
lab status <stack>
```

Use `rebuild` after changes that require container recreation, such as Compose, environment, mount, or host-override changes. `--prune` additionally removes unused Docker images after the update completes.

### Container operations

```bash
lab start -c <container>
lab stop -c <container>
lab restart -c <container>
```

`update` and `rebuild` are stack-level only and not available for individual containers.

### Logs

```bash
lab logs -c <container>
lab logs -c <container> -f
```

### Prune

```bash
lab prune
lab prune -v
```

System-wide pruning removes stopped containers, unused networks, unused images, and unused build cache, and always requires explicit confirmation. Add `-v` to also remove unused volumes — this is a real data-loss risk for volumes belonging to stacks that are currently stopped, so use it deliberately.

## Git workflow

The repository is the source of truth for the Lab manager, Compose stacks, host stack lists, and host-specific overrides. Typical workflow:

```text
edit
  ↓
git commit
  ↓
git push
  ↓
git pull on other hosts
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