#!/usr/bin/env bash
set +x
set -Eeuo pipefail
umask 077

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
unit_dir=/etc/systemd/system
service=cashlenx-backup.service
timer=cashlenx-backup.timer
marker='# CashLenX repository-owned backup schedule.'
action="${1:-}"
case "$action" in
  install|uninstall) ;;
  *) printf 'Usage: %s install|uninstall\n' "$0" >&2; exit 2 ;;
esac
[[ "$(id -u)" == 0 ]] || { printf 'Run this installer as root.\n' >&2; exit 1; }
command -v systemctl >/dev/null 2>&1 || { printf 'systemctl is required.\n' >&2; exit 1; }

# Reject systemd specifiers, whitespace, quotes, escapes and shell metacharacters
# rather than interpolating potentially ambiguous paths into unit directives.
[[ "$project_dir" =~ ^/[A-Za-z0-9_./-]+$ ]] || {
  printf 'Unsupported project path: only ASCII letters, digits, slash, dot, underscore and hyphen are supported.\n' >&2
  exit 1
}
for unit in "$service" "$timer"; do
  target="$unit_dir/$unit"
  if [[ -e "$target" || -L "$target" ]]; then
    [[ -f "$target" && ! -L "$target" ]] || { printf 'Refusing non-regular unit target.\n' >&2; exit 1; }
    IFS= read -r first_line < "$target"
    [[ "$first_line" == "$marker" ]] || { printf 'Refusing to overwrite or remove an unowned unit.\n' >&2; exit 1; }
  fi
done

if [[ "$action" == uninstall ]]; then
  # Disabling/stopping the timer never interrupts an already-running backup.
  if [[ -f "$unit_dir/$timer" ]]; then
    systemctl disable --now "$timer"
  fi
  rm -f -- "$unit_dir/$service" "$unit_dir/$timer"
  systemctl daemon-reload
  printf 'Backup schedule uninstalled; backup artifacts and environment file preserved.\n'
  exit 0
fi

cd "$project_dir"
. "$project_dir/scripts/lib/container_lifecycle.sh"
env_file="$(resolve_env_file)"
[[ "$env_file" =~ ^/[A-Za-z0-9_./-]+$ ]] || {
  printf 'Unsupported ENV_FILE path: only ASCII letters, digits, slash, dot, underscore and hyphen are supported.\n' >&2
  exit 1
}
work_dir="$(mktemp -d)"
was_enabled=false
systemctl is-enabled --quiet "$timer" && was_enabled=true
for unit in "$service" "$timer"; do
  [[ ! -f "$unit_dir/$unit" ]] || cp -- "$unit_dir/$unit" "$work_dir/previous-$unit"
done
rollback=true
cleanup() {
  local code=$?
  trap - EXIT
  if [[ "$rollback" == true ]]; then
    for unit in "$service" "$timer"; do
      if [[ -f "$work_dir/previous-$unit" ]]; then
        cp -- "$work_dir/previous-$unit" "$unit_dir/$unit"
      else
        rm -f -- "$unit_dir/$unit"
      fi
    done
    systemctl daemon-reload || true
    if [[ "$was_enabled" == true ]]; then
      systemctl enable "$timer" || true
    else
      systemctl disable "$timer" || true
    fi
    printf 'Schedule installation failed; previous unit files and enablement restored (check systemctl for rollback errors).\n' >&2
  fi
  rm -rf -- "$work_dir"
  exit "$code"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

while IFS= read -r line || [[ -n "$line" ]]; do
  line="${line//@PROJECT_DIR@/$project_dir}"
  line="${line//@ENV_FILE@/$env_file}"
  printf '%s\n' "$line"
done < "$project_dir/scripts/data-protection/$service" > "$work_dir/$service"
cp -- "$project_dir/scripts/data-protection/$timer" "$work_dir/$timer"
for unit in "$service" "$timer"; do
  install -m 0644 -- "$work_dir/$unit" "$unit_dir/$unit"
done
systemctl daemon-reload
# Deliberately no --now/start/restart: Persistent=true may trigger a catch-up.
systemctl enable "$timer"
rollback=false
printf 'Backup schedule installed and enabled, not started. Start the timer explicitly after verification.\n'
