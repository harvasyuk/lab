# Changelog

All notable changes to this project are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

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