# ------------------------------------------------------------
# lab config
#
# Prints the fully resolved Compose configuration for one stack,
# including common env, stack env, and host override if present.
# ------------------------------------------------------------

cmd_config() {
	[[ $# -eq 1 ]] || error "Usage: $0 config <stack>"

	local stack=$1

	is_stack "$stack" ||
		error "Stack '$stack' not found"

	compose_for_stack "$stack" config
}
