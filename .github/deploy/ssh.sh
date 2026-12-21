# SSH helpers for the VM adapters (vm-docker, vm-docker-tunnel). Sourced by an adapter; not run on its own.
#
# Variables: SSH_HOST, SSH_USER (default deploy), SSH_KNOWN_HOSTS (the host's key line, pinned)
# Secret: SSH_PRIVATE_KEY
# An adapter may set SSH_PROXY_COMMAND (e.g. through Cloudflare Access) and SSH_MULTIPLEX=1 (one connection for the
# whole job, so a slow proxy is started once) before the first `remote`.

_ssh_setup() {
  [ -n "${_SSH_READY:-}" ] && return
  [ -n "${SSH_PRIVATE_KEY:-}" ] || die "Set the secret SSH_PRIVATE_KEY."
  local kh; kh=$(need SSH_KNOWN_HOSTS)
  mkdir -p ~/.ssh && chmod 700 ~/.ssh
  printf '%s\n' "$SSH_PRIVATE_KEY" > ~/.ssh/deploy_key && chmod 600 ~/.ssh/deploy_key
  printf '%s\n' "$kh" > ~/.ssh/known_hosts_deploy
  SSH_TARGET="$(var SSH_USER deploy)@$(need SSH_HOST)"
  SSH_OPTS=(-i ~/.ssh/deploy_key -o UserKnownHostsFile=~/.ssh/known_hosts_deploy -o StrictHostKeyChecking=yes -o BatchMode=yes)
  [ -z "${SSH_PROXY_COMMAND:-}" ] || SSH_OPTS+=(-o "ProxyCommand=$SSH_PROXY_COMMAND")
  [ "${SSH_MULTIPLEX:-0}" != 1 ] || SSH_OPTS+=(-o ControlMaster=auto -o "ControlPath=$HOME/.ssh/cm-%C" -o ControlPersist=120)
  _SSH_READY=1
}

# remote 'script' args...: run a bash script on the VM with positional arguments (no string gluing)
# (ssh joins its arguments into one remote command line, so each argument is quoted with %q first)
remote() {
  _ssh_setup; local script=$1; shift
  ssh "${SSH_OPTS[@]}" "$SSH_TARGET" "bash -s -- $(printf '%q ' "$@")" <<<"set -euo pipefail; $script"
}

# remote_in 'command': run a fixed command on the VM with this job's stdin (an image stream)
remote_in() { _ssh_setup; ssh "${SSH_OPTS[@]}" "$SSH_TARGET" "$1"; }
