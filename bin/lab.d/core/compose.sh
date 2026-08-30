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

	[[ -d "$dir" ]] ||
		error "Stack directory does not exist: $dir"

	[[ -f "$file" ]] ||
		error "Compose file does not exist: $file"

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
# Update helpers
# ------------------------------------------------------------

update_stack() {
	local stack=$1
	local failed=false

	log "Pulling stack: $stack"
	if ! run_stack "$stack" pull; then
		warn "Pull failed for stack: $stack; continuing with apply."
		failed=true
	fi

	# Still run `up -d` after a pull failure. This lets Compose use
	# already-present images where possible and gives unaffected
	# services in the stack a chance to start/update.
	log "Applying stack: $stack"
	if ! run_stack "$stack" up -d; then
		warn "Apply failed for stack: $stack."
		failed=true
	fi

	[[ "$failed" == "false" ]]
}

update_all_stacks() {
	local -a stacks=()
	local -a failed_stacks=()
	local stack

	mapfile -t stacks < <(get_stacks)

	for stack in "${stacks[@]}"; do
		[[ -n "$stack" ]] || continue

		if ! is_stack "$stack"; then
			warn "Skipping missing stack: $stack"
			continue
		fi

		if ! update_stack "$stack"; then
			failed_stacks+=("$stack")
		fi
	done

	if ((${#failed_stacks[@]} > 0)); then
		printf '%sUpdate completed with failures in %d stack(s):%s\n' \
			"$RED" \
			"${#failed_stacks[@]}" \
			"$RESET" >&2

		for stack in "${failed_stacks[@]}"; do
			printf '  - %s\n' "$stack" >&2
		done

		return 1
	fi

	return 0
}

# ------------------------------------------------------------
# Prune helpers
#
# Both call sites require interactive confirmation.
# Image pruning after "update" is opt-in via --prune, since it
# removes ALL unused images system-wide, including ones backing
# stacks you've intentionally stopped.
# ------------------------------------------------------------

prune_images_after_update() {
	confirm "This will remove all unused images (docker image prune -a)." || return 0

	log "🧹 Pruning unused images..."
	docker image prune -a --force
}

prune_system() {
	printf '%s⚠️  This will remove:%s\n' "$YELLOW" "$RESET"
	printf '%s   - stopped containers%s\n' "$YELLOW" "$RESET"
	printf '%s   - unused networks%s\n' "$YELLOW" "$RESET"
	printf '%s   - unused images%s\n' "$YELLOW" "$RESET"
	printf '%s   - unused build cache%s\n' "$YELLOW" "$RESET"
	printf '%sVolumes will NOT be removed.%s\n' "$YELLOW" "$RESET"

	confirm "Proceed with system-wide prune?" || return 0

	log "💥 Pruning..."
	docker system prune -a --force
}

prune_volumes() {
	printf '%s⚠️  This will remove ALL unused volumes, including named%s\n' "$YELLOW" "$RESET"
	printf '%svolumes belonging to stacks that are currently stopped.%s\n' "$YELLOW" "$RESET"
	printf '%sThis is real data loss if a stopped stack still needs it.%s\n' "$YELLOW" "$RESET"

	confirm "Proceed with removing all unused volumes?" || return 0

	log "💥 Pruning unused volumes..."
	docker volume prune -a --force
}

# ------------------------------------------------------------
# Status
# ------------------------------------------------------------

show_status() {
	local stack=${1:-}

	if [[ -n "$stack" ]]; then
		is_stack "$stack" ||
			error "Stack '$stack' not found"

		log "Status: $stack"
		compose_for_stack "$stack" ps
		return
	fi

	local -a stacks=()
	mapfile -t stacks < <(get_stacks)

	local s
	for s in "${stacks[@]}"; do
		[[ -n "$s" ]] || continue

		if ! is_stack "$s"; then
			continue
		fi

		printf '%s--- %s ---%s\n' "$GREEN" "$s" "$RESET"
		compose_for_stack "$s" ps
		printf '\n'
	done
}

# ------------------------------------------------------------
# Stack-level dispatcher
# ------------------------------------------------------------

handle_stack_action() {
	local action=$1
	local stack=$2
	local do_prune=${3:-false}

	is_stack "$stack" ||
		error "Stack '$stack' not found"

	case "$action" in
	start)
		log "🚀 Starting stack: $stack"
		run_stack "$stack" up -d
		;;

	stop)
		log "🛑 Stopping stack: $stack"
		run_stack "$stack" down
		;;

	restart)
		# Fast path: no recreation, does not pick up file changes.
		log "🔄 Restarting stack: $stack"
		run_stack "$stack" restart
		;;

	rebuild)
		# Full path: down + up, picks up compose/env changes.
		log "🛑 Stopping stack: $stack"
		run_stack "$stack" down

		log "🚀 Starting stack: $stack"
		run_stack "$stack" up -d
		;;

	update)
		update_stack "$stack"

		if [[ "$do_prune" == "true" ]]; then
			prune_images_after_update
		fi
		;;

	*)
		error "Unsupported stack action: $action"
		;;
	esac
}

# ------------------------------------------------------------
# All-stack dispatcher
# ------------------------------------------------------------

handle_all_action() {
	local action=$1
	local do_prune=${2:-false}
	local failed=false

	case "$action" in
	start)
		if ! run_all_stacks \
			forward \
			"Starting" \
			up -d; then
			failed=true
		fi
		;;

	stop)
		log "🛑 Stopping all stacks..."
		printf '%sExecuting Order 66...%s\n' "$YELLOW" "$RESET"

		# Dependencies/infrastructure stop last.
		if ! run_all_stacks \
			reverse \
			"Stopping" \
			down; then
			failed=true
		fi
		;;

	restart)
		# Fast path: no recreation, does not pick up file changes.
		log "🔄 Restarting all stacks..."

		if ! run_all_stacks \
			forward \
			"Restarting" \
			restart; then
			failed=true
		fi
		;;

	rebuild)
		log "🛑 Stopping all stacks..."
		printf '%sExecuting Order 66...%s\n' "$YELLOW" "$RESET"

		if ! run_all_stacks \
			reverse \
			"Stopping" \
			down; then
			failed=true
		fi

		log "🚀 Starting all stacks..."

		if ! run_all_stacks \
			forward \
			"Starting" \
			up -d; then
			failed=true
		fi
		;;

	update)
		if ! update_all_stacks; then
			failed=true
		fi

		if [[ "$do_prune" == "true" ]]; then
			prune_images_after_update
		fi
		;;

	*)
		error "Unsupported action: $action"
		;;
	esac

	if [[ "$failed" == "true" ]]; then
		warn "Lab completed '$action' with one or more failures."
		return 1
	fi

	return 0
}
