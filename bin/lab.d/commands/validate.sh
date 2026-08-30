# ------------------------------------------------------------
# lab validate
#
# Validates local Lab structure, host configuration, configured
# stacks, and their fully merged Docker Compose configuration.
# Does not modify containers or files.
# ------------------------------------------------------------

cmd_validate() {
	local failed=0
	local docker_ok=true
	local stack

	log "Validating Lab for host: $HOST"

	if [[ -d "$SERVICES_DIR" ]]; then
		printf '  OK      services directory\n'
	else
		warn "Services directory does not exist: $SERVICES_DIR"
		failed=1
	fi

	if [[ -f "$HOST_CONFIG" ]]; then
		printf '  OK      host config: %s\n' "$HOST_CONFIG"
	else
		warn "No host config found: $HOST_CONFIG"
		failed=1
	fi

	if ! command -v docker >/dev/null 2>&1; then
		warn "docker is not installed or not in PATH"
		docker_ok=false
		failed=1
	elif ! docker compose version >/dev/null 2>&1; then
		warn "Docker Compose plugin is not available"
		docker_ok=false
		failed=1
	else
		printf '  OK      Docker Compose\n'
	fi

	# Cannot validate stack membership until the host config exists.
	if [[ ! -f "$HOST_CONFIG" ]]; then
		return 1
	fi

	if ! bash -n "$HOST_CONFIG"; then
		warn "Host config contains invalid Bash syntax: $HOST_CONFIG"
		return 1
	fi

	source "$HOST_CONFIG"

	if ! stacks_declared; then
		warn "Host config does not define STACKS: $HOST_CONFIG"
		return 1
	fi

	while IFS= read -r stack; do
		[[ -n "$stack" ]] || continue

		if ! is_stack "$stack"; then
			warn "Stack '$stack' is configured but missing a Compose file in $(stack_dir "$stack")"
			failed=1
			continue
		fi

		if [[ "$docker_ok" == "true" ]]; then
			if compose_for_stack "$stack" config >/dev/null; then
				printf '  OK      stack: %s\n' "$stack"
			else
				warn "Compose validation failed for stack: $stack"
				failed=1
			fi
		else
			printf '  SKIP    Compose validation: %s\n' "$stack"
		fi
	done < <(get_stacks)

	if [[ "$failed" -ne 0 ]]; then
		warn "Validation failed."
		return 1
	fi

	printf '%sValidation successful.%s\n' "$GREEN" "$RESET"
}
