# shellcheck shell=bash
# ------------------------------------------------------------
# Container actions
#
# -c refers to an actual Docker container name/ID.
# It does not assume container_name == Compose service name.
#
# Only containers that belong to one of Lab's stacks (their
# Compose project matches a stack under services/) are accepted,
# so lab never touches containers it does not manage.
# ------------------------------------------------------------

# Prints the container's Compose project, or nothing.
container_project() {
	docker container inspect \
		--format '{{ index .Config.Labels "com.docker.compose.project" }}' \
		"$1" 2>/dev/null
}

require_lab_container() {
	local container=$1
	local project

	docker container inspect "$container" >/dev/null 2>&1 ||
		usage_error "Container '$container' not found"

	project=$(container_project "$container") || project=""

	if [[ -z "$project" ]] || ! is_stack "$project"; then
		usage_error "Container '$container' is not managed by lab (Compose project: '${project:-none}')"
	fi
}

run_container() {
	local container=$1
	local action=$2

	require_lab_container "$container"

	log "Action '$action' on container: $container"

	case "$action" in
	start | stop | restart)
		docker container "$action" "$container" >/dev/null ||
			error "Could not $action container: $container"
		;;
	*)
		usage_error "Unsupported container action: $action"
		;;
	esac
}

# ------------------------------------------------------------
# Logs
#
#   lab logs <stack> [service] [-f] [--tail N]
#   lab logs -c <container> [-f] [--tail N]
#
# Default tail is 200 lines.
# ------------------------------------------------------------

cmd_logs() {
	local follow=false
	local tail=200
	local container=""
	local -a positional=()

	while (($# > 0)); do
		case "$1" in
		-f | --follow) follow=true ;;
		--tail)
			[[ $# -ge 2 && "$2" =~ ^([0-9]+|all)$ ]] ||
				usage_error "--tail needs a number of lines or 'all'"
			tail=$2
			shift
			;;
		-c)
			[[ $# -ge 2 ]] || usage_error "Usage: lab logs -c <container> [-f] [--tail N]"
			container=$2
			shift
			;;
		-*) usage_error "Unknown option for 'logs': $1" ;;
		*) positional+=("$1") ;;
		esac
		shift
	done

	local -a log_args=(--tail "$tail")
	[[ "$follow" == "true" ]] && log_args+=(--follow)

	if [[ -n "$container" ]]; then
		[[ ${#positional[@]} -eq 0 ]] ||
			usage_error "Usage: lab logs -c <container> [-f] [--tail N]"

		require_lab_container "$container"
		docker logs "${log_args[@]}" "$container" ||
			error "Could not read logs for container: $container"
		return 0
	fi

	[[ ${#positional[@]} -ge 1 && ${#positional[@]} -le 2 ]] ||
		usage_error "Usage: lab logs <stack> [service] [-f] [--tail N]"

	local stack=${positional[0]}
	is_stack "$stack" ||
		usage_error "Stack '$stack' not found in $SERVICES_DIR"

	compose_for_stack "$stack" logs "${log_args[@]}" "${positional[@]:1}" ||
		error "Could not read logs for stack: $stack"
}
