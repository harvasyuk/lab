# ------------------------------------------------------------
# Container actions
#
# -c refers to an actual Docker container name/ID.
# It does not assume container_name == Compose service name.
# ------------------------------------------------------------

run_container() {
	local container=$1
	local action=$2

	docker container inspect "$container" >/dev/null 2>&1 ||
		error "Container '$container' not found"

	log "Action '$action' on container: $container"

	case "$action" in
	start)
		docker container start "$container"
		;;

	stop)
		docker container stop "$container"
		;;

	restart)
		docker container restart "$container"
		;;

	*)
		error "Unsupported container action: $action"
		;;
	esac
}

# ------------------------------------------------------------
# Logs
# ------------------------------------------------------------

show_logs() {
	local container=$1
	local follow=${2:-}

	docker container inspect "$container" >/dev/null 2>&1 ||
		error "Container '$container' not found"

	if [[ "$follow" == "-f" ]]; then
		docker logs -f "$container"
	else
		docker logs --tail 200 "$container"
	fi
}
