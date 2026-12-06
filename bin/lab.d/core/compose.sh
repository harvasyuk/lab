# shellcheck shell=bash
# ------------------------------------------------------------
# Compose runner
#
# Env layering for each stack:
#
#   1. services/.env
#   2. services/<stack>/.env (if present)
#
# Later --env-file values override earlier ones.
# Nothing is sourced into this shell.
# ------------------------------------------------------------

compose_for_stack() {
	local stack=$1
	shift

	local dir
	local file
	local local_env
	local override_file

	dir=$(stack_dir "$stack")
	file=$(stack_file "$stack")
	local_env=$(stack_env_file "$stack")
	override_file=$(stack_override_file "$stack")

	if [[ ! -d "$dir" ]]; then
		warn "Stack directory does not exist: $dir"
		return 1
	fi

	if [[ ! -f "$file" ]]; then
		warn "Compose file does not exist: $file"
		return 1
	fi

	local -a compose_cmd=(
		docker compose
		--project-directory "$dir"
	)

	# Common values are available to every stack.
	if [[ -f "$COMMON_ENV_FILE" ]]; then
		compose_cmd+=(--env-file "$COMMON_ENV_FILE")
	fi

	# Stack-specific values extend/override the common env.
	if [[ -f "$local_env" ]]; then
		compose_cmd+=(--env-file "$local_env")
	fi

	compose_cmd+=(
		-f "$file"
	)

	# Apply this host's stack-specific Compose override, if present.
	if [[ -f "$override_file" ]]; then
		compose_cmd+=(
			-f "$override_file"
		)
	fi

	"${compose_cmd[@]}" "$@"
}

# ------------------------------------------------------------
# Single-stack operations
#
# Each returns 0 on success and 1 on failure; none of them exit.
# Callers decide how failures are summarised and reported.
#
# WAIT_ARGS is set by cmd_stack_action when --wait is given.
# ------------------------------------------------------------

WAIT_ARGS=()

# up -d: creates missing containers, recreates those whose
# Compose/env configuration changed, starts stopped ones and
# removes containers of services deleted from the Compose file.
stack_up() {
	local stack=$1
	shift

	compose_for_stack "$stack" up -d --remove-orphans "${WAIT_ARGS[@]}" "$@"
}

# One phase of a stack action. Usage:
#   stack_phase <phase> <stack> [service...]
stack_phase() {
	local phase=$1
	local stack=$2
	shift 2

	case "$phase" in
	start)
		log "🚀 Starting stack: $stack"
		stack_up "$stack" "$@"
		;;
	stop)
		log "🛑 Stopping stack: $stack"
		compose_for_stack "$stack" stop "$@"
		;;
	restart)
		# Fast path: no recreation, does not pick up file changes.
		log "🔄 Restarting stack: $stack"
		compose_for_stack "$stack" restart "$@"
		;;
	down)
		log "🛑 Removing stack: $stack"
		compose_for_stack "$stack" down --remove-orphans
		;;
	pull)
		log "Pulling stack: $stack"
		compose_for_stack "$stack" pull "$@"
		;;
	apply)
		log "Applying stack: $stack"
		stack_up "$stack" "$@"
		;;
	*)
		warn "Internal error: unknown stack phase '$phase'"
		return 1
		;;
	esac
}

# ------------------------------------------------------------
# Multi-stack runner
#
# Runs one phase over every configured stack in the given order.
# A failing stack does not stop the loop. Failed stacks are added
# to FAILED_STACKS (each once).
# ------------------------------------------------------------

FAILED_STACKS=()

mark_failed() {
	local stack=$1
	local s

	for s in "${FAILED_STACKS[@]}"; do
		[[ "$s" == "$stack" ]] && return 0
	done

	FAILED_STACKS+=("$stack")
}

run_phase_all() {
	local order=$1
	local phase=$2

	local -a stacks=()
	local stack
	local i

	mapfile -t stacks < <(get_stacks)

	if [[ "$order" == "reverse" ]]; then
		local -a reversed=()
		for ((i = ${#stacks[@]} - 1; i >= 0; i--)); do
			reversed+=("${stacks[$i]}")
		done
		stacks=("${reversed[@]}")
	fi

	for stack in "${stacks[@]}"; do
		if ! is_stack "$stack"; then
			warn "Stack '$stack' is configured but has no Compose file in $(stack_dir "$stack")"
			mark_failed "$stack"
			continue
		fi

		if ! stack_phase "$phase" "$stack"; then
			warn "${phase^} failed for stack: $stack; continuing."
			mark_failed "$stack"
		fi
	done
}

# Prints the failure summary and returns the exit code for an
# all-stack operation: 0 (all ok), 3 (some failed), 1 (all failed).
all_stacks_result() {
	local action=$1
	local total

	total=$(get_stacks | wc -l)

	if ((${#FAILED_STACKS[@]} == 0)); then
		success "Lab completed '$action' for all stacks."
		return "$EXIT_OK"
	fi

	printf '%s%s failed for %d of %d stack(s):%s\n' \
		"$RED" "${action^}" "${#FAILED_STACKS[@]}" "$total" "$RESET" >&2

	local stack
	for stack in "${FAILED_STACKS[@]}"; do
		printf '  - %s\n' "$stack" >&2
	done

	if ((${#FAILED_STACKS[@]} >= total)); then
		return "$EXIT_FAILED"
	fi

	return "$EXIT_PARTIAL"
}

# ------------------------------------------------------------
# Actions
#
#   start    up -d (forward order)
#   stop     stop, containers kept (reverse order)
#   restart  restart in place (forward order)
#   down     down: containers and networks removed (reverse order)
#   rebuild  down (reverse) then up -d (forward)
#   update   pull every stack first, then up -d every stack, so a
#            stack that provides DNS (e.g. Pi-hole) restarting
#            cannot break later pulls
# ------------------------------------------------------------

run_action_all() {
	local action=$1

	case "$action" in
	start) run_phase_all forward start ;;
	stop) run_phase_all reverse stop ;;
	restart) run_phase_all forward restart ;;
	down) run_phase_all reverse down ;;
	rebuild)
		run_phase_all reverse down
		run_phase_all forward start
		;;
	update)
		run_phase_all forward pull
		run_phase_all forward apply
		;;
	esac
}

# Returns 0 or 1.
run_action_stack() {
	local action=$1
	local stack=$2
	shift 2

	local failed=false

	case "$action" in
	start | stop | restart | down)
		stack_phase "$action" "$stack" "$@" || failed=true
		;;
	rebuild)
		# Even if down fails, try to bring the stack back up.
		stack_phase down "$stack" || failed=true
		stack_phase start "$stack" || failed=true
		;;
	update)
		# Still run `up -d` after a pull failure. This lets Compose use
		# already-present images where possible and gives unaffected
		# services in the stack a chance to start/update.
		if ! stack_phase pull "$stack" "$@"; then
			warn "Pull failed for stack: $stack; continuing with apply."
			failed=true
		fi
		stack_phase apply "$stack" "$@" || failed=true
		;;
	esac

	[[ "$failed" == "false" ]]
}

# ------------------------------------------------------------
# lab start|stop|restart|down|rebuild|update [stack [service...]]
#                                       [--wait] [--prune]
# lab start|stop|restart -c <container>
#
# Exits with the action's result code.
# ------------------------------------------------------------

cmd_stack_action() {
	local action=$1
	shift

	local do_prune=false
	local do_wait=false
	local container=""
	local -a positional=()

	while (($# > 0)); do
		case "$1" in
		--prune)
			[[ "$action" == "update" ]] ||
				usage_error "--prune is only valid with 'update'"
			do_prune=true
			;;
		--wait)
			case "$action" in
			start | rebuild | update) do_wait=true ;;
			*) usage_error "--wait is only valid with start, rebuild and update" ;;
			esac
			;;
		-c)
			[[ $# -ge 2 ]] || usage_error "Usage: lab $action -c <container>"
			container=$2
			shift
			;;
		-*)
			usage_error "Unknown option for '$action': $1"
			;;
		*)
			positional+=("$1")
			;;
		esac
		shift
	done

	# Container target.
	if [[ -n "$container" ]]; then
		[[ ${#positional[@]} -eq 0 ]] ||
			usage_error "Usage: lab $action -c <container>"

		case "$action" in
		start | stop | restart) ;;
		*) usage_error "Container-level '$action' is not supported. Target the stack (or 'lab $action <stack> <service>') instead." ;;
		esac

		acquire_lock
		run_container "$container" "$action"
		exit "$EXIT_OK"
	fi

	local stack="${positional[0]:-}"
	local -a services=("${positional[@]:1}")

	if [[ ${#services[@]} -gt 0 ]]; then
		case "$action" in
		down | rebuild)
			usage_error "'$action' works on whole stacks only. Use 'lab stop <stack> <service>' or 'lab start <stack> <service>'."
			;;
		esac
	fi

	if [[ "$do_wait" == "true" ]]; then
		WAIT_ARGS=(--wait --wait-timeout "${LAB_WAIT_TIMEOUT:-120}")
	fi

	if [[ -n "$stack" ]]; then
		valid_stack_name "$stack" ||
			usage_error "Invalid stack name: $stack"

		is_stack "$stack" ||
			usage_error "Stack '$stack' not found in $SERVICES_DIR"

		# Bringing up a stack that this host does not list is almost
		# always a mistake when services/ is shared between hosts.
		# Stopping or removing one is how you retire it, so allow that.
		case "$action" in
		start | restart | rebuild | update)
			is_configured_stack "$stack" ||
				usage_error "Stack '$stack' is not enabled on host '$HOST'. Add it to STACKS in $HOST_CONFIG first."
			;;
		esac
	fi

	# Ask before taking the lock, so a waiting prompt never blocks
	# other lab runs. Declining skips only the prune.
	if [[ "$do_prune" == "true" ]]; then
		if ! confirm "After the update, remove all unused images (docker image prune -a)?"; then
			do_prune=false
		fi
	fi

	acquire_lock

	local rc=$EXIT_OK

	if [[ -n "$stack" ]]; then
		if ! run_action_stack "$action" "$stack" "${services[@]}"; then
			warn "Lab completed '$action' for stack '$stack' with failures."
			rc=$EXIT_FAILED
		fi
	else
		if [[ "$action" == "stop" || "$action" == "down" || "$action" == "rebuild" ]]; then
			printf '%sExecuting Order 66...%s\n' "$YELLOW" "$RESET" >&2
		fi

		run_action_all "$action"
		all_stacks_result "$action" || rc=$?
	fi

	if [[ "$do_prune" == "true" ]]; then
		log "🧹 Pruning unused images..."
		if ! docker image prune -a --force; then
			warn "Image prune failed."
			[[ "$rc" -eq "$EXIT_OK" ]] && rc=$EXIT_FAILED
		fi
	fi

	exit "$rc"
}

# ------------------------------------------------------------
# lab prune [--volumes]
#
# Removing ALL unused images also removes images backing stacks
# that are intentionally stopped; -v/--volumes additionally
# removes their named volumes, which is real data loss.
# ------------------------------------------------------------

cmd_prune() {
	local do_volumes=false

	while (($# > 0)); do
		case "$1" in
		-v | --volumes) do_volumes=true ;;
		*) usage_error "'prune' does not accept a stack or container target (got: $1)" ;;
		esac
		shift
	done

	printf '%s⚠️  This will remove:%s\n' "$YELLOW" "$RESET" >&2
	printf '%s   - stopped containers%s\n' "$YELLOW" "$RESET" >&2
	printf '%s   - unused networks%s\n' "$YELLOW" "$RESET" >&2
	printf '%s   - unused images%s\n' "$YELLOW" "$RESET" >&2
	printf '%s   - unused build cache%s\n' "$YELLOW" "$RESET" >&2

	if [[ "$do_volumes" == "true" ]]; then
		printf '%s   - ALL unused volumes, including named volumes of stopped stacks%s\n' "$YELLOW" "$RESET" >&2
		printf '%s     (real data loss if a stopped stack still needs them)%s\n' "$YELLOW" "$RESET" >&2
	else
		printf '%sVolumes will NOT be removed.%s\n' "$YELLOW" "$RESET" >&2
	fi

	confirm "Proceed with system-wide prune?" || exit "$EXIT_OK"

	acquire_lock

	log "💥 Pruning..."
	docker system prune -a --force ||
		error "docker system prune failed"

	if [[ "$do_volumes" == "true" ]]; then
		log "💥 Pruning unused volumes..."
		docker volume prune -a --force ||
			error "docker volume prune failed"
	fi

	exit "$EXIT_OK"
}

# ------------------------------------------------------------
# lab status [stack]
# ------------------------------------------------------------

cmd_status() {
	[[ $# -le 1 ]] || usage_error "Usage: lab status [stack]"

	local stack=${1:-}

	if [[ -n "$stack" ]]; then
		is_stack "$stack" ||
			usage_error "Stack '$stack' not found in $SERVICES_DIR"

		compose_for_stack "$stack" ps ||
			error "Could not read status for stack: $stack"
		return
	fi

	local -a stacks=()
	mapfile -t stacks < <(get_stacks)

	local s
	local failed=false
	for s in "${stacks[@]}"; do
		if ! is_stack "$s"; then
			warn "Stack '$s' is configured but has no Compose file in $(stack_dir "$s")"
			failed=true
			continue
		fi

		printf -- '--- %s ---\n' "$s"
		compose_for_stack "$s" ps || failed=true
		printf '\n'
	done

	[[ "$failed" == "false" ]] || exit "$EXIT_PARTIAL"
}
