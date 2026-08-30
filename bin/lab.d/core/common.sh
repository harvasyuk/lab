# ------------------------------------------------------------
# Terminal colors
# ------------------------------------------------------------

if [[ -t 1 ]]; then
	readonly YELLOW=$'\033[1;33m'
	readonly RED=$'\033[1;31m'
	readonly GREEN=$'\033[1;32m'
	readonly RESET=$'\033[0m'
else
	readonly YELLOW=""
	readonly RED=""
	readonly GREEN=""
	readonly RESET=""
fi

# ------------------------------------------------------------
# Logging helpers
# ------------------------------------------------------------

log() {
	printf '%s[%s] %s%s\n' \
		"$YELLOW" \
		"$(date +'%H:%M:%S')" \
		"$*" \
		"$RESET"
}

warn() {
	printf '%s⚠️  Warning: %s%s\n' \
		"$YELLOW" \
		"$*" \
		"$RESET" >&2
}

error() {
	printf '%sError: %s%s\n' \
		"$RED" \
		"$*" \
		"$RESET" >&2
	exit 1
}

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
# Used before any destructive/system-wide action.
# Always requires the literal word "yes" - anything else aborts.
# ------------------------------------------------------------

confirm() {
	local prompt=$1
	local reply

	printf '%s%s%s\n' "$YELLOW" "$prompt" "$RESET"
	read -rp "Type 'yes' to continue: " reply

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
		error "No host config found: $HOST_CONFIG"

	source "$HOST_CONFIG"

	stacks_declared ||
		error "Host config does not define STACKS: $HOST_CONFIG"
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
		error "docker is not installed or not in PATH"

	docker compose version >/dev/null 2>&1 ||
		error "Docker Compose plugin is not available"

	[[ -d "$SERVICES_DIR" ]] ||
		error "Services directory does not exist: $SERVICES_DIR"
}

# ------------------------------------------------------------
# Locking
#
# Prevents overlapping invocations (e.g. a cron-triggered
# "update" racing a manual "restart") from touching the same
# stacks concurrently.
# ------------------------------------------------------------

acquire_lock() {
	exec 200>"$LOCK_FILE"

	if ! flock -n 200; then
		error "Another lab operation is already running (lock: $LOCK_FILE)"
	fi
}
