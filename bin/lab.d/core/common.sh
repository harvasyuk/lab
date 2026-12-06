# shellcheck shell=bash
# ------------------------------------------------------------
# Exit codes
#
# Part of Lab's interface: scripts and tools calling lab rely on
# them, so existing values never change meaning.
# ------------------------------------------------------------

readonly EXIT_OK=0
readonly EXIT_FAILED=1
readonly EXIT_USAGE=2
readonly EXIT_PARTIAL=3
readonly EXIT_LOCKED=4
readonly EXIT_CONFIG=5
readonly EXIT_CONFIRM=6
readonly EXIT_DOCKER=7

# ------------------------------------------------------------
# Terminal colors
#
# Messages go to stderr, so colour depends on stderr being a
# terminal. NO_COLOR (https://no-color.org) or --no-color
# disables it.
# ------------------------------------------------------------

YELLOW=""
RED=""
GREEN=""
RESET=""

setup_colors() {
	if [[ -t 2 && -z "${NO_COLOR:-}" ]]; then
		YELLOW=$'\033[1;33m'
		RED=$'\033[1;31m'
		GREEN=$'\033[1;32m'
		RESET=$'\033[0m'
	else
		YELLOW=""
		RED=""
		GREEN=""
		RESET=""
	fi
}

# ------------------------------------------------------------
# Logging helpers
#
# All of these write to stderr; stdout is reserved for command
# output.
# ------------------------------------------------------------

log() {
	printf '%s[%s] %s%s\n' \
		"$YELLOW" \
		"$(date +'%H:%M:%S')" \
		"$*" \
		"$RESET" >&2
}

success() {
	printf '%s%s%s\n' "$GREEN" "$*" "$RESET" >&2
}

warn() {
	printf '%s⚠️  Warning: %s%s\n' \
		"$YELLOW" \
		"$*" \
		"$RESET" >&2
}

# die <exit-code> <message...>
die() {
	local code=$1
	shift

	printf '%sError: %s%s\n' \
		"$RED" \
		"$*" \
		"$RESET" >&2
	exit "$code"
}

error() {
	die "$EXIT_FAILED" "$@"
}

usage_error() {
	die "$EXIT_USAGE" "$@"
}

# Reached only on an unexpected failure (a bug, or a command that
# was not wrapped in explicit error handling).
on_error() {
	local status=$?
	local line=$1
	local command=$2

	printf '%sError: command failed at line %s: %s%s\n' \
		"$RED" \
		"$line" \
		"$command" \
		"$RESET" >&2

	exit "$status"
}

# ------------------------------------------------------------
# Confirmation helper
#
# Used before any destructive/system-wide action, and always
# before the lock is taken so a waiting prompt never blocks other
# lab runs.
#
#   --yes           -> proceeds without asking
#   interactive     -> requires the literal word "yes"; anything
#                      else returns 1 (caller decides what that means)
#   no terminal     -> exits with EXIT_CONFIRM, so scripts and cron
#                      jobs fail loudly instead of silently skipping
# ------------------------------------------------------------

confirm() {
	local prompt=$1
	local reply=""

	if [[ "$ASSUME_YES" == "true" ]]; then
		return 0
	fi

	if [[ ! -t 0 ]]; then
		die "$EXIT_CONFIRM" "Confirmation required: $prompt Re-run with --yes to proceed."
	fi

	printf '%s%s%s\n' "$YELLOW" "$prompt" "$RESET" >&2
	read -rp "Type 'yes' to continue: " reply || true

	if [[ "$reply" != "yes" ]]; then
		log "Aborted."
		return 1
	fi
}

# ------------------------------------------------------------
# Host configuration
# ------------------------------------------------------------

load_host_config() {
	[[ -f "$HOST_CONFIG" ]] ||
		die "$EXIT_CONFIG" "No host config found: $HOST_CONFIG (run 'lab init', or set LAB_HOST)"

	bash -n "$HOST_CONFIG" 2>/dev/null ||
		die "$EXIT_CONFIG" "Host config contains invalid Bash syntax: $HOST_CONFIG"

	# shellcheck source=/dev/null
	source "$HOST_CONFIG"

	stacks_declared ||
		die "$EXIT_CONFIG" "Host config does not define STACKS: $HOST_CONFIG"
}

# ------------------------------------------------------------
# True if the stack list is usable: either dynamic discovery
# is on, or a STACKS array is declared. Doesn't error — callers
# decide how to react to "false".
# ------------------------------------------------------------

stacks_declared() {
	[[ "$LAB_DYNAMIC" == "true" ]] || declare -p STACKS >/dev/null 2>&1
}

# ------------------------------------------------------------
# Dependency checks
# ------------------------------------------------------------

check_dependencies() {
	command -v docker >/dev/null 2>&1 ||
		die "$EXIT_DOCKER" "docker is not installed or not in PATH"

	docker compose version >/dev/null 2>&1 ||
		die "$EXIT_DOCKER" "Docker Compose plugin is not available"

	[[ -d "$SERVICES_DIR" ]] ||
		die "$EXIT_CONFIG" "Services directory does not exist: $SERVICES_DIR"
}

# ------------------------------------------------------------
# Locking
#
# Prevents overlapping invocations (e.g. a cron-triggered
# "update" racing a manual "restart") from touching the same
# stacks concurrently.
#
# The lock lives in the Lab directory (owned by whoever runs lab)
# rather than /tmp, where a file created by root would block
# later non-root runs. LAB_LOCK_TIMEOUT (seconds, default 0)
# makes lab wait for a running operation instead of failing.
# ------------------------------------------------------------

acquire_lock() {
	local timeout=${LAB_LOCK_TIMEOUT:-0}

	if ! { exec 200>>"$LOCK_FILE"; } 2>/dev/null; then
		error "Cannot open lock file: $LOCK_FILE (check its owner and permissions)"
	fi

	if ! flock -w "$timeout" 200; then
		die "$EXIT_LOCKED" "Another lab operation is already running (lock: $LOCK_FILE)"
	fi
}
