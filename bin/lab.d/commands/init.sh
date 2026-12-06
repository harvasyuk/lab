# shellcheck shell=bash
# ------------------------------------------------------------
# lab init
#
# Initializes the base Lab directory structure for this host.
# Existing files are never overwritten.
# ------------------------------------------------------------

cmd_init() {
	local example_dir="$SERVICES_DIR/example"
	local example_file="$example_dir/docker-compose.example.yaml"
	local common_env="$SERVICES_DIR/.env"
	local example_env="$example_dir/.env"
	local created=0
	local timezone
	local puid
	local pgid

	log "Initializing Lab for host: $HOST"

	puid="${SUDO_UID:-$(id -u)}"
	pgid="${SUDO_GID:-$(id -g)}"

	if command -v timedatectl >/dev/null 2>&1; then
		timezone="$(timedatectl show -p Timezone --value 2>/dev/null || true)"
	fi

	if [[ -z "${timezone:-}" && -f /etc/timezone ]]; then
		timezone="$(</etc/timezone)"
	fi

	timezone="${timezone:-UTC}"

	local dir
	for dir in \
		"$LAB_DIR/config" \
		"$LAB_DIR/data" \
		"$LAB_DIR/secrets" \
		"$SERVICES_DIR" \
		"$HOST_DIR"; do
		if [[ -d "$dir" ]]; then
			printf '  exists  %s\n' "$dir"
		else
			mkdir -p "$dir"
			printf '  create  %s\n' "$dir"
			created=1
		fi
	done

	if [[ -f "$HOST_CONFIG" ]]; then
		printf '  exists  %s\n' "$HOST_CONFIG"
	else
		cat >"$HOST_CONFIG" <<'EOF_HOST'
# Stacks enabled on this host.
# Order controls startup/update order; shutdown uses reverse order.
STACKS=(
    example
)
EOF_HOST
		printf '  create  %s\n' "$HOST_CONFIG"
		created=1
	fi

	if [[ -f "$common_env" ]]; then
		printf '  exists  %s\n' "$common_env"
	else
		cat >"$common_env" <<EOF_ENV
# Common environment variables available to all stacks.
TZ=$timezone
PUID=$puid
PGID=$pgid

# Example variables used by the example stack.
EXAMPLE_COMMON=from-common-env

# Stack-local .env files can override common values.
EXAMPLE_OVERRIDE=from-common-env
EOF_ENV
		printf '  create  %s\n' "$common_env"
		created=1
	fi

	if [[ ! -d "$example_dir" ]]; then
		mkdir -p "$example_dir"
		printf '  create  %s\n' "$example_dir"
		created=1
	fi

	if [[ -f "$example_env" ]]; then
		printf '  exists  %s\n' "$example_env"
	else
		cat >"$example_env" <<'EOF_ENV'
# Environment variables specific to this stack.
EXAMPLE_STACK=from-example-env

# This overrides the same variable from services/.env.
EXAMPLE_OVERRIDE=from-example-env
EOF_ENV
		printf '  create  %s\n' "$example_env"
		created=1
	fi

	if [[ -f "$example_file" ]]; then
		printf '  exists  %s\n' "$example_file"
	else
		cat >"$example_file" <<'EOF_COMPOSE'
services:
  hello-world:
    image: hello-world:latest
    # Demonstrates common + stack-local .env interpolation.
    environment:
      EXAMPLE_COMMON: ${EXAMPLE_COMMON}
      EXAMPLE_STACK: ${EXAMPLE_STACK}
      EXAMPLE_OVERRIDE: ${EXAMPLE_OVERRIDE}
EOF_COMPOSE
		printf '  create  %s\n' "$example_file"
		created=1
	fi

	if [[ "$created" -eq 0 ]]; then
		log "Lab is already initialized."
	else
		log "Lab initialization complete."
	fi

	printf '\n'
	printf 'Try the example stack:\n'
	printf '  lab config example\n'
	printf '  lab start example\n'
	printf '  lab status example\n'
}
