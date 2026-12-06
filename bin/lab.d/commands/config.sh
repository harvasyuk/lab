# shellcheck shell=bash
# ------------------------------------------------------------
# lab config
#
# Prints the fully resolved Compose configuration for one stack,
# including common env, stack env, and host override if present.
# ------------------------------------------------------------

cmd_config() {
	[[ $# -eq 1 ]] || usage_error "Usage: lab config <stack>"

	local stack=$1

	is_stack "$stack" ||
		usage_error "Stack '$stack' not found in $SERVICES_DIR"

	compose_for_stack "$stack" config ||
		die "$EXIT_CONFIG" "Compose configuration is invalid for stack: $stack"
}
