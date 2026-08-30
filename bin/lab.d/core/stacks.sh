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

is_stack() {
	local stack=$1
	local dir
	dir=$(stack_dir "$stack")
	local file
	file=$(stack_file "$stack")
	[[ -d "$dir" && -f "$file" ]]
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
	if [[ "$LAB_DYNAMIC" == "true" ]]; then
		list_stacks
	else
		printf '%s\n' "${STACKS[@]}"
	fi
}

warn_missing_stacks() {
	local stack

	while IFS= read -r stack; do
		[[ -n "$stack" ]] || continue

		if ! is_stack "$stack"; then
			warn "stack '$stack' is listed but missing a compose file in $(stack_dir "$stack")"
		fi
	done < <(get_stacks)
}

# ------------------------------------------------------------
# Stack actions
# ------------------------------------------------------------

run_stack() {
	local stack=$1
	shift

	is_stack "$stack" ||
		error "Stack '$stack' not found"

	compose_for_stack "$stack" "$@"
}

run_stack_from_list() {
	local stack=$1
	local description=$2
	shift 2

	if ! is_stack "$stack"; then
		warn "Skipping missing stack: $stack"
		return 0
	fi

	log "$description stack: $stack"

	if ! compose_for_stack "$stack" "$@"; then
		warn "$description failed for stack: $stack; continuing."
		return 1
	fi
}

# Usage:
#   run_all_stacks forward "Starting" up -d
#   run_all_stacks reverse "Stopping" down
#
# A failed stack does not stop the loop. All remaining stacks are
# attempted, then the function returns non-zero after printing a
# summary of the failures.
run_all_stacks() {
	local order=$1
	local description=$2
	shift 2

	local -a compose_args=("$@")
	local -a stacks=()
	local -a failed_stacks=()
	local stack
	local i

	mapfile -t stacks < <(get_stacks)

	case "$order" in
	forward)
		for stack in "${stacks[@]}"; do
			if ! run_stack_from_list \
				"$stack" \
				"$description" \
				"${compose_args[@]}"; then
				failed_stacks+=("$stack")
			fi
		done
		;;

	reverse)
		for ((i = ${#stacks[@]} - 1; i >= 0; i--)); do
			stack=${stacks[$i]}

			if ! run_stack_from_list \
				"$stack" \
				"$description" \
				"${compose_args[@]}"; then
				failed_stacks+=("$stack")
			fi
		done
		;;

	*)
		error "Internal error: invalid stack order '$order'"
		;;
	esac

	if ((${#failed_stacks[@]} > 0)); then
		printf '%s%s failed for %d stack(s):%s\n' \
			"$RED" \
			"$description" \
			"${#failed_stacks[@]}" \
			"$RESET" >&2

		for stack in "${failed_stacks[@]}"; do
			printf '  - %s\n' "$stack" >&2
		done

		return 1
	fi

	return 0
}
