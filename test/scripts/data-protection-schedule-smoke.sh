#!/usr/bin/env bash
set -Eeuo pipefail
trap 'printf "Schedule smoke failed at line %s (exit %s)\n" "$LINENO" "$?" >&2' ERR

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
fixture="$(mktemp -d)"
fixture="$(cd "$fixture" && pwd -P)"
trap 'rm -rf -- "$fixture"' EXIT
copy="$fixture/project"
mkdir -p "$copy/scripts/data-protection" "$copy/scripts/lib" "$fixture/bin" "$fixture/units"
cp "$project_dir/scripts/data-protection/"{scheduled-backup.sh,install-schedule.sh,cashlenx-backup.service,cashlenx-backup.timer} "$copy/scripts/data-protection/"
cp "$project_dir/scripts/lib/container_lifecycle.sh" "$copy/scripts/lib/"
printf 'TIMEZONE=Asia/Shanghai\nBACKUP_ROOT=%s/backups\n' "$fixture" > "$copy/selected.env"
printf 'BACKUP_ROOT=%s/default-backups\n' "$fixture" > "$copy/default.env"

# All seams live in this isolated copy: no production override for the clock,
# backup command, unit directory, root identity, or systemctl is introduced.
printf '%s\n' '#!/usr/bin/env bash' 'set -euo pipefail' \
  '[[ "$TZ" == "${EXPECTED_TZ:-Asia/Shanghai}" ]]' \
  'printf "%s\n" "$TEST_DATE"' > "$fixture/bin/date"
printf '%s\n' '#!/usr/bin/env bash' 'printf "0\n"' > "$fixture/bin/id"
printf '%s\n' '#!/usr/bin/env bash' 'set -euo pipefail' \
  'printf "%s\n" "$*" >> "$SYSTEMCTL_LOG"' \
  '[[ "${1:-}" != is-enabled ]] || exit 1' \
  'if [[ "${FAIL_ENABLE:-false}" == true && "${1:-}" == enable ]]; then exit 29; fi' > "$fixture/bin/systemctl"
printf '%s\n' '#!/usr/bin/env bash' 'set -euo pipefail' \
  '[[ "$ENV_FILE" == "$EXPECTED_ENV" ]]' \
  'printf "%s\n" "$1" >> "$TIER_LOG"' \
  'if [[ "${HOLD_BACKUP:-false}" == true ]]; then' \
  '  : > "$READY_FILE"' \
  '  while [[ ! -f "$RELEASE_FILE" ]]; do sleep 0.05; done' \
  'fi' \
  'if [[ "$1" == "${FAIL_TIER:-none}" ]]; then exit 23; fi' > "$copy/scripts/data-protection/backup.sh"
chmod +x "$fixture/bin/"*
export PATH="$fixture/bin:$PATH"
export TIER_LOG="$fixture/tiers" SYSTEMCTL_LOG="$fixture/systemctl"
export EXPECTED_ENV="$copy/selected.env" ENV_FILE=selected.env
export READY_FILE="$fixture/ready" RELEASE_FILE="$fixture/release"
scheduler="$copy/scripts/data-protection/scheduled-backup.sh"

assert_tiers() {
  local expected="$1" actual
  actual="$(< "$TIER_LOG")"
  [[ "$actual" == "$expected" ]] || { printf 'Unexpected tier sequence: %s\n' "$actual" >&2; exit 1; }
}
run_date() {
  export TEST_DATE="$1"
  : > "$TIER_LOG"
  bash "$scheduler"
  assert_tiers "$2"
  [[ ! -e "$fixture/backups/.scheduled-backup.lock" ]]
}
run_date '2 17' daily
run_date '7 08' $'daily\nweekly'
run_date '3 01' $'daily\nmonthly'
run_date '7 01' $'daily\nweekly\nmonthly'
# Missing TIMEZONE defaults to Asia/Shanghai; explicit UTC is honored too.
ENV_FILE=default.env EXPECTED_ENV="$copy/default.env" run_date '2 17' daily
printf 'TIMEZONE=UTC\nBACKUP_ROOT=%s/backups\n' "$fixture" > "$copy/utc.env"
ENV_FILE=utc.env EXPECTED_ENV="$copy/utc.env" EXPECTED_TZ=UTC run_date '2 17' daily

for failing in daily weekly monthly; do
  : > "$TIER_LOG"
  code=0
  TEST_DATE='7 01' FAIL_TIER="$failing" bash "$scheduler" || code=$?
  [[ "$code" == 23 ]] || { printf 'Failure code not preserved: %s\n' "$code" >&2; exit 1; }
  case "$failing" in
    daily) assert_tiers daily ;;
    weekly) assert_tiers $'daily\nweekly' ;;
    monthly) assert_tiers $'daily\nweekly\nmonthly' ;;
  esac
  [[ ! -e "$fixture/backups/.scheduled-backup.lock" ]]
done

: > "$TIER_LOG"
TEST_DATE='2 17' HOLD_BACKUP=true bash "$scheduler" &
first_pid=$!
for ((attempt=0; attempt<200; attempt++)); do
  [[ ! -f "$READY_FILE" ]] || break
  sleep 0.05
done
[[ -f "$READY_FILE" ]] || { printf 'First scheduler did not reach stub.\n' >&2; exit 1; }
code=0
output="$(TEST_DATE='2 17' bash "$scheduler" 2>&1)" || code=$?
[[ "$code" != 0 && "$output" == *'serialization lock'* ]]
: > "$RELEASE_FILE"
wait "$first_pid"
assert_tiers daily
[[ ! -e "$fixture/backups/.scheduled-backup.lock" ]]

# Redirect only the isolated installer's literal destination to a scratch dir.
installer="$copy/scripts/data-protection/install-schedule.sh"
source_text="$(< "$installer")"
source_text="${source_text/unit_dir=\/etc\/systemd\/system/unit_dir=$fixture\/units}"
printf '%s\n' "$source_text" > "$installer"
: > "$SYSTEMCTL_LOG"
bash "$installer" install
service_text="$(< "$fixture/units/cashlenx-backup.service")"
[[ "$service_text" == *"WorkingDirectory=$copy"* ]]
[[ "$service_text" == *"Environment=ENV_FILE=$copy/selected.env"* ]]
[[ "$service_text" == *"ExecStart=/bin/bash $copy/scripts/data-protection/scheduled-backup.sh"* ]]
[[ "$service_text" == *'User=root'* ]]
timer_text="$(< "$fixture/units/cashlenx-backup.timer")"
[[ "$timer_text" == *'OnCalendar=*-*-* 03:30:00 Asia/Shanghai'* && "$timer_text" == *'Persistent=true'* ]]
bash "$installer" install
while IFS= read -r call; do
  case "$call" in
    *--now*|start*|restart*) printf 'Installer must not start a timer or backup.\n' >&2; exit 1 ;;
  esac
done < "$SYSTEMCTL_LOG"
assert_tiers daily
code=0
FAIL_ENABLE=true bash "$installer" install || code=$?
[[ "$code" == 29 && "$(< "$fixture/units/cashlenx-backup.service")" == "$service_text" ]]
bash "$installer" uninstall
[[ ! -e "$fixture/units/cashlenx-backup.service" && ! -e "$fixture/units/cashlenx-backup.timer" ]]
bash "$installer" uninstall
code=0
FAIL_ENABLE=true bash "$installer" install || code=$?
[[ "$code" == 29 && ! -e "$fixture/units/cashlenx-backup.service" && ! -e "$fixture/units/cashlenx-backup.timer" ]]
printf 'Unowned unit\n' > "$fixture/units/cashlenx-backup.service"
if bash "$installer" install; then printf 'Expected unowned unit refusal.\n' >&2; exit 1; fi
[[ "$(< "$fixture/units/cashlenx-backup.service")" == 'Unowned unit' ]]
printf 'Data protection schedule smoke checks passed.\n'
