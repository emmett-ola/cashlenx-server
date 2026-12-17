#!/usr/bin/env bash
set +x
set -Eeuo pipefail
umask 077

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
cd "$project_dir"
. "$project_dir/scripts/lib/container_lifecycle.sh"
env_file="$(resolve_env_file)"
export ENV_FILE="$env_file"

# Read selected values without sourcing executable shell from the env file.
timezone="$(read_env_value TIMEZONE)"
timezone="${timezone:-Asia/Shanghai}"
if [[ "$timezone" != UTC && ! "$timezone" =~ ^[A-Za-z_]+(/[A-Za-z0-9_+-]+)+$ ]] ||
  [[ "$timezone" == Etc/GMT* || ! -f "/usr/share/zoneinfo/$timezone" ]]; then
  printf 'TIMEZONE must name an installed IANA timezone.\n' >&2
  exit 1
fi
backup_root="$(read_env_value BACKUP_ROOT)"
backup_root="${backup_root:-$project_dir/backups}"
[[ "$backup_root" == /* ]] || backup_root="$project_dir/$backup_root"
mkdir -p -- "$backup_root"
backup_root="$(realpath "$backup_root")"
[[ "$backup_root" != / && "$backup_root" != "$project_dir" ]] || {
  printf 'BACKUP_ROOT must not resolve to a filesystem or repository root.\n' >&2
  exit 1
}

# Atomic, nonblocking, portable lock shared by all scheduler invocations that
# target this root. Never guess whether a stale lock is safe to remove.
lock_dir="$backup_root/.scheduled-backup.lock"
if ! mkdir -- "$lock_dir" 2>/dev/null; then
  printf 'Scheduled backup refused: serialization lock is held or unavailable.\n' >&2
  exit 1
fi
trap 'rmdir -- "$lock_dir"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP

# One local-date snapshot prevents tier selection from straddling midnight.
local_date="$(TZ="$timezone" date '+%u %d')"
read -r weekday month_day <<< "$local_date"
[[ "$weekday" =~ ^[1-7]$ && "$month_day" =~ ^(0[1-9]|[12][0-9]|3[01])$ ]] || {
  printf 'Could not determine the timezone-local backup date.\n' >&2
  exit 1
}
tiers=(daily)
[[ "$weekday" != 7 ]] || tiers+=(weekly)
[[ "$month_day" != 01 ]] || tiers+=(monthly)
for tier in "${tiers[@]}"; do
  # Do not wrap this call in a conditional: preserve backup.sh errexit and code.
  bash "$project_dir/scripts/data-protection/backup.sh" "$tier"
done
