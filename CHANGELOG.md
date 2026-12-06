# Changelog

All notable changes to this project are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.2.0] - 2026-12-06
### Changed (breaking)
- `lab stop` now runs `docker compose stop` and keeps containers. The old
  behaviour (remove containers and networks) is the new `lab down`.
- Prompts no longer silently cancel when there is no terminal: `prune` and
  `update --prune` exit with code 6 unless `--yes` is given.
- Exit codes now distinguish usage errors (2), partial failures (3), a busy
  lock (4), invalid configuration (5), missing confirmation (6) and missing
  Docker/Compose (7). See the README.
- Progress messages, warnings and errors go to stderr; stdout carries only
  command output.
- `start`, `restart`, `rebuild` and `update` refuse stacks that are not in the
  host's `STACKS`. `stop`, `down`, `status`, `logs` and `config` still accept them.
- `-c <container>` only accepts containers that belong to a Lab stack.
- The lock file moved from `/tmp/lab.lock` to `<lab-root>/.lab.lock`.

### Added
- `lab down [stack]`.
- Service targets: `lab start|stop|restart|update <stack> <service...>`.
- `lab logs <stack> [service]`, plus `--tail N` for all logs.
- `--wait` for `start`, `rebuild` and `update` (Compose `--wait`).
- Global `-y/--yes` and `--no-color` flags; `NO_COLOR` is honoured.
- `LAB_HOST`, `LAB_LOCK_FILE`, `LAB_LOCK_TIMEOUT` and `LAB_WAIT_TIMEOUT`
  environment variables; `LAB_DYNAMIC` can be set in the host config.
- `prune --volumes` (long form of `-v`).
- `lab validate` warns when `services/` or `hosts/` are not committed to git.
- README section on keeping your configuration in your own repository with
  this one as `upstream`.

### Fixed
- `lab update` (all stacks) pulls every stack before applying any, so a DNS
  stack restarting mid-update no longer breaks later pulls.
- `start` passes `--remove-orphans`, so services deleted from a Compose file
  are removed.
- `update --prune` asks for confirmation before the update starts instead of
  holding the lock while waiting at a prompt.
- A failed single-stack update no longer exits through the generic
  "command failed at line" handler, and `rebuild` still tries to start a stack
  whose `down` failed.
- Stack names are validated so they can't point outside `services/`.

## [0.1.0] - 2026-08-30
### Added
- `lab init` — bootstraps the host directory structure (`config/`, `data/`,
  `secrets/`, `services/`) and creates an example stack
- `lab validate` — checks services directory, host config, Docker Compose
  availability, and validates each configured stack's merged Compose config
- `lab config <stack>` — prints the fully resolved Compose configuration
  for a stack
- `lab version`
- `lab start|stop|restart|rebuild|update` — for a single stack or all stacks
  at once, with stack ordering (forward for start/update, reverse for stop)
- `lab start|stop|restart -c <container>` — target an individual container
  directly
- `lab status [stack]` and `lab logs -c <container> [-f]`
- `lab prune [-v]` — system-wide cleanup with interactive confirmation
  (`-v` also removes unused volumes)
- Layered environment variables: common `services/.env` merged with
  per-stack `.env` overrides
- Per-host Compose overrides via `hosts/<hostname>/overrides/<stack>.yaml`
- Lock file to prevent overlapping invocations (e.g. cron update vs. manual restart)