# shellcheck shell=bash
# ------------------------------------------------------------
# lab validate
#
# Validates local Lab structure, host configuration, configured
# stacks, and their fully merged Docker Compose configuration.
# Also warns when the host's configuration is not committed to
# git. Does not modify containers or files.
#
# Exit codes: 0 valid, 5 invalid configuration, 7 Docker or
# Compose unavailable (configuration otherwise valid).
# ------------------------------------------------------------

cmd_validate() {
	local failed=false
	local docker_ok=true
	local stack

	log "Validating Lab for host: $HOST"

	if [[ -d "$SERVICES_DIR" ]]; then
		printf '  OK      services directory\n'
	else
		warn "Services directory does not exist: $SERVICES_DIR"
		failed=true
	fi

	if [[ -f "$HOST_CONFIG" ]]; then
		printf '  OK      host config: %s\n' "$HOST_CONFIG"
	else
		warn "No host config found: $HOST_CONFIG"
		failed=true
	fi

	if ! command -v docker >/dev/null 2>&1; then
		warn "docker is not installed or not in PATH"
		docker_ok=false
	elif ! docker compose version >/dev/null 2>&1; then
		warn "Docker Compose plugin is not available"
		docker_ok=false
	else
		printf '  OK      Docker Compose\n'
	fi

	validate_git_state

	# Cannot validate stack membership until the host config exists.
	[[ -f "$HOST_CONFIG" ]] || exit "$EXIT_CONFIG"

	if ! bash -n "$HOST_CONFIG"; then
		warn "Host config contains invalid Bash syntax: $HOST_CONFIG"
		exit "$EXIT_CONFIG"
	fi

	# shellcheck source=/dev/null
	source "$HOST_CONFIG"

	if ! stacks_declared; then
		warn "Host config does not define STACKS: $HOST_CONFIG"
		exit "$EXIT_CONFIG"
	fi

	while IFS= read -r stack; do
		if ! valid_stack_name "$stack"; then
			warn "Invalid stack name in STACKS: '$stack'"
			failed=true
			continue
		fi

		if ! is_stack "$stack"; then
			warn "Stack '$stack' is configured but missing a Compose file in $(stack_dir "$stack")"
			failed=true
			continue
		fi

		if [[ "$docker_ok" == "true" ]]; then
			if compose_for_stack "$stack" config --quiet; then
				printf '  OK      stack: %s\n' "$stack"
			else
				warn "Compose validation failed for stack: $stack"
				failed=true
			fi
		else
			printf '  SKIP    Compose validation: %s\n' "$stack"
		fi
	done < <(get_stacks)

	if [[ "$failed" == "true" ]]; then
		warn "Validation failed."
		exit "$EXIT_CONFIG"
	fi

	if [[ "$docker_ok" != "true" ]]; then
		warn "Configuration is valid, but Docker Compose is unavailable."
		exit "$EXIT_DOCKER"
	fi

	success "Validation successful."
}

# ------------------------------------------------------------
# Git state (warnings only)
#
# The intended setup is a private repository of your own that
# tracks services/ and hosts/ (see README, "Using Lab for your
# own setup"). Warn when that configuration is not committed.
# ------------------------------------------------------------

validate_git_state() {
	command -v git >/dev/null 2>&1 || return 0
	git -C "$LAB_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1 || return 0

	local -a config_paths=()
	[[ -d "$LAB_DIR/services" ]] && config_paths+=(services)
	[[ -d "$LAB_DIR/hosts" ]] && config_paths+=(hosts)
	((${#config_paths[@]} > 0)) || return 0

	local tracked
	tracked=$(git -C "$LAB_DIR" ls-files -- "${config_paths[@]}" 2>/dev/null) || tracked=""

	if [[ -z "$tracked" ]]; then
		warn "services/ and hosts/ are not committed to git. Track them in your own private repository (see README, 'Using Lab for your own setup')."
		return 0
	fi

	local changes
	changes=$(git -C "$LAB_DIR" status --porcelain -- "${config_paths[@]}" 2>/dev/null) || changes=""

	if [[ -n "$changes" ]]; then
		warn "Uncommitted changes in services/ or hosts/:"
		printf '%s\n' "$changes" | sed 's/^/          /' >&2
	else
		printf '  OK      configuration committed to git\n'
	fi
}
