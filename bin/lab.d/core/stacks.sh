# shellcheck shell=bash
# ------------------------------------------------------------
# Stack paths
# ------------------------------------------------------------

stack_dir() {
	printf '%s/%s\n' "$SERVICES_DIR" "$1"
}

# Tries a few naming conventions, in order of preference.
# Returns the first one that exists; otherwise prints the
# canonical expected path (used for error messages).
stack_file() {
	local stack=$1
	local dir
	dir=$(stack_dir "$stack")

	local candidate
	for candidate in \
		"docker-compose.$stack.yaml" \
		"compose.$stack.yaml" \
		"compose.yaml" \
		"docker-compose.yaml"; do
		if [[ -f "$dir/$candidate" ]]; then
			printf '%s/%s\n' "$dir" "$candidate"
			return 0
		fi
	done

	# Nothing found - return the canonical name for error messages.
	printf '%s/docker-compose.%s.yaml\n' "$dir" "$stack"
}

stack_env_file() {
	printf '%s/%s/.env\n' "$SERVICES_DIR" "$1"
}

stack_override_file() {
	printf '%s/hosts/%s/overrides/%s.yaml\n' "$LAB_DIR" "$HOST" "$1"
}

# A stack name is a single path segment; this keeps names like
# "../x" from escaping services/.
valid_stack_name() {
	[[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]
}

# True if the stack exists on disk (directory + Compose file).
is_stack() {
	local stack=$1
	valid_stack_name "$stack" || return 1

	local dir
	dir=$(stack_dir "$stack")
	local file
	file=$(stack_file "$stack")
	[[ -d "$dir" && -f "$file" ]]
}

# True if the stack is enabled for this host.
is_configured_stack() {
	local stack=$1
	local s

	while IFS= read -r s; do
		[[ "$s" == "$stack" ]] && return 0
	done < <(get_stacks)

	return 1
}

# ------------------------------------------------------------
# Stack discovery
# ------------------------------------------------------------

list_stacks() {
	local file
	local dir
	local stack

	while IFS= read -r file; do
		dir=$(dirname "$file")
		stack=$(basename "$dir")
		printf '%s\n' "$stack"
	done < <(
		find "$SERVICES_DIR" \
			-mindepth 2 \
			-maxdepth 2 \
			-type f \
			\( -name 'docker-compose.*.yaml' -o -name 'compose.*.yaml' -o -name 'compose.yaml' -o -name 'docker-compose.yaml' \) \
			-print
	) | sort -u
}

get_stacks() {
	local stack

	if [[ "$LAB_DYNAMIC" == "true" ]]; then
		list_stacks
	else
		for stack in "${STACKS[@]}"; do
			[[ -n "$stack" ]] && printf '%s\n' "$stack"
		done
	fi
	return 0
}
