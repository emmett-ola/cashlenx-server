#!/usr/bin/env bash
set -Eeuo pipefail
trap 'printf "Restore-drill smoke failed at line %s (exit %s)\n" "$LINENO" "$?" >&2' ERR

project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
# Never use the operator's environment, keys, runtime, or system temp directory.
fixture="$(mktemp -d "$project_dir/.restore-drill-smoke.XXXXXXXX")"
export TMPDIR="$fixture/tmp"
mkdir -p "$TMPDIR"
trap 'rm -rf -- "$fixture"' EXIT
copy="$fixture/project"
mkdir -p "$copy/scripts/data-protection" "$copy/docker/dependencies" "$fixture/bin"
cp "$project_dir/scripts/data-protection/restore-drill.sh" "$copy/scripts/data-protection/"
script="$copy/scripts/data-protection/restore-drill.sh"

# Synthetic pins belong only to the copied project; no real image is inspected.
printf 'MONGO_IMAGE=mongo:smoke@sha256:%064d\nMYSQL_IMAGE=mysql:smoke@sha256:%064d\n' 0 0 > "$copy/docker/dependencies/images.env"
printf 'synthetic-local-smoke-passphrase\n' > "$copy/key"
printf 'BACKUP_ENCRYPTION_KEY_FILE=key\nRESTORE_DRILL_EVIDENCE_DIR=evidence\n' > "$copy/selected.env"

# This fake is the only docker reachable by the real script copies. Unknown
# commands fail closed, and detached auto-remove is rejected like nerdctl 2.2.2.
cat > "$fixture/bin/docker" <<'DOCKER'
#!/usr/bin/env bash
set -Eeuo pipefail
fail() { printf 'Fake docker: %s\n' "$*" >&2; exit 99; }
case "${1:-}" in
  image)
    [[ "$#" == 3 && "$2" == inspect && "$3" == "$EXPECTED_IMAGE" ]] || fail 'unexpected image inspection'
    printf 'inspect\n' >> "$STATE/events"
    ;;
  run)
    shift
    detached=false auto_remove=false network='' name='' tmpfs=''
    while (( $# )); do
      case "$1" in
        --detach|-d) detached=true; shift ;;
        --rm) auto_remove=true; shift ;;
        --network) network="$2"; shift 2 ;;
        --name) name="$2"; shift 2 ;;
        --tmpfs) tmpfs="$2"; shift 2 ;;
        --env) shift 2 ;;
        *) [[ "$#" == 1 && "$1" == "$EXPECTED_IMAGE" ]] || fail 'unexpected run argument'; shift ;;
      esac
    done
    [[ "$name" == cashlenx-restore-drill-"$DATABASE"-* ]] || fail 'container name changed'
    printf '%s\n' "$name" > "$STATE/name"
    if [[ "$detached" == true && "$auto_remove" == true ]]; then
      printf 'reject-detached-rm\n' >> "$STATE/events"
      printf 'cannot specify --rm with --detach\n' >&2
      exit 125
    fi
    [[ "$detached" == true && "$auto_remove" == false && "$network" == none ]] || fail 'detached/network isolation changed'
    if [[ "$DATABASE" == mysql ]]; then
      [[ "$tmpfs" == /var/lib/mysql:rw,noexec,nosuid,size=1g ]] || fail 'MySQL tmpfs changed'
    else
      [[ -z "$tmpfs" ]] || fail 'unexpected MongoDB tmpfs'
    fi
    : > "$STATE/active"
    printf 'launch\n' >> "$STATE/events"
    # Simulate a runtime that creates the named container but returns failure.
    [[ "$MODE" != partial ]] || exit 47
    printf 'synthetic-container-id\n'
    ;;
  rm)
    [[ "$#" == 3 && "$2" == -f && "$3" == "$(< "$STATE/name")" ]] || fail 'cleanup name/flags changed'
    rm -f "$STATE/active"
    printf 'remove\n' >> "$STATE/events"
    ;;
  cp)
    [[ "$DATABASE" == mongodb && "$#" == 3 && -s "$2" && "$3" == "$(< "$STATE/name"):/tmp/database.archive.gz" ]] || fail 'unexpected copy'
    printf 'copy\n' >> "$STATE/events"
    [[ "$MODE" != post-launch ]] || exit 48
    ;;
  exec)
    shift
    interactive=false
    while (( $# )); do
      case "$1" in
        -i) interactive=true; shift ;;
        --env) [[ "$2" == MYSQL_PWD=* ]] || fail 'unexpected exec environment'; shift 2 ;;
        *) break ;;
      esac
    done
    [[ -f "$STATE/active" && "$1" == "$(< "$STATE/name")" ]] || fail 'exec without named container'
    shift
    case "$1" in
      mongosh)
        [[ "$DATABASE" == mongodb ]] || fail 'wrong database client'
        if [[ "$*" == *'ping: 1'* ]]; then phase=ready; else
          [[ "$*" == *"n.includes('schema_migrations')"* ]] || fail 'MongoDB migration verification changed'
          phase=verify
        fi
        ;;
      mysqladmin) [[ "$DATABASE" == mysql ]] || fail 'wrong database client'; phase=ready ;;
      mysql)
        [[ "$DATABASE" == mysql ]] || fail 'wrong database client'
        if [[ "$interactive" == true ]]; then
          phase=restore
          input="$(</dev/stdin)"
          [[ "$input" == 'SELECT 1; -- synthetic restore payload' ]] || fail 'SQL input not restored'
        else
          [[ "$*" == *"table_name = 'schema_migrations'"* ]] || fail 'MySQL migration verification changed'
          phase=verify
        fi
        ;;
      sh)
        [[ "$DATABASE" == mongodb && "$*" == *mongorestore* && "$*" == *--gzip* && "$*" == *--drop* ]] || fail 'MongoDB restore changed'
        phase=restore
        ;;
      *) fail 'unexpected exec command' ;;
    esac
    printf '%s\n' "$phase" >> "$STATE/events"
    if [[ "$phase" == ready && ( "$MODE" == INT || "$MODE" == TERM ) ]]; then
      # Signal the foreground script directly: background Bash may inherit
      # ignored SIGINT, which would not exercise its installed INT trap.
      kill -s "$MODE" "$PPID"
      exit 0
    fi
    [[ "$phase" != restore || "$MODE" != post-launch ]] || exit 48
    if [[ "$phase" == verify ]]; then
      if [[ "$DATABASE" == mysql ]]; then
        if [[ "$MODE" == verification ]]; then printf '3\n0\n'; else printf '3\n1\n'; fi
      else
        [[ "$MODE" != verification ]] || exit 3
        printf '3\n'
      fi
    fi
    ;;
  *) fail 'unexpected runtime command' ;;
esac
DOCKER
chmod +x "$fixture/bin/docker"
export PATH="$fixture/bin:$PATH"

# macOS may provide shasum rather than GNU sha256sum. Both compute real hashes.
if ! command -v sha256sum >/dev/null 2>&1; then
  cat > "$fixture/bin/sha256sum" <<'CHECKSUM'
#!/usr/bin/env bash
exec shasum -a 256 "$@"
CHECKSUM
  chmod +x "$fixture/bin/sha256sum"
fi
for database in mongodb mysql; do
  content="$fixture/$database-content"
  mkdir -p "$content"
  printf 'FORMAT_VERSION=1\nDATABASE_TYPE=%s\nDATABASE_NAME=smoke_db\n' "$database" > "$content/metadata.env"
  if [[ "$database" == mongodb ]]; then
    payload=database.archive.gz
    printf 'synthetic MongoDB archive; consumed only by fake docker\n' > "$content/$payload"
  else
    payload=database.sql
    printf 'SELECT 1; -- synthetic restore payload\n' > "$content/$payload"
  fi
  (
    cd "$content"
    sha256sum metadata.env "$payload" > manifest.sha256
    tar -czf "$fixture/$database.tar.gz" metadata.env "$payload" manifest.sha256
  )
  openssl enc -aes-256-cbc -pbkdf2 -iter 200000 -md sha256 -pass stdin \
    -in "$fixture/$database.tar.gz" -out "$fixture/$database.enc" < "$copy/key"
  (cd "$fixture"; sha256sum "$database.enc" > "$database.enc.sha256")
done

assert_events() {
  local expected="$1" actual
  actual="$(< "$STATE/events")"
  [[ "$actual" == "$expected" ]] || {
    printf 'Unexpected events for %s/%s:\n%s\nExpected:\n%s\n' "$DATABASE" "$MODE" "$actual" "$expected" >&2
    exit 1
  }
}
run_case() {
  local database="$1" mode="$2" target="$3" expected_code="$4" code=0 evidence text hash
  export DATABASE="$database" MODE="$mode" STATE="$fixture/state-$database-$mode"
  export EXPECTED_IMAGE
  printf -v EXPECTED_IMAGE '%s:smoke@sha256:%064d' "${database/mongodb/mongo}" 0
  mkdir -p "$STATE"
  : > "$STATE/events"
  rm -rf "$copy/evidence"
  # Foreground execution is important for the real INT trap (see fake above).
  ENV_FILE=selected.env bash "$target" "$fixture/$database.enc" > "$STATE/output" 2>&1 || code=$?
  [[ "$code" == "$expected_code" ]] || {
    printf 'Unexpected exit for %s/%s: %s (expected %s)\n%s\n' "$database" "$mode" "$code" "$expected_code" "$(< "$STATE/output")" >&2
    exit 1
  }
  [[ ! -e "$STATE/active" ]]
  # The script's mktemp directory must also be removed on every exit path.
  local leftovers=("$TMPDIR"/tmp.*)
  [[ ! -e "${leftovers[0]}" ]]
  if [[ "$mode" == success ]]; then
    local files=("$copy/evidence/"*.json)
    [[ "${#files[@]}" == 1 && -f "${files[0]}" ]]
    evidence="${files[0]}"
    local name
    name="$(< "$STATE/name")"
    [[ "$(basename "$evidence")" == "${name#cashlenx-}.json" ]]
    text="$(< "$evidence")"
    hash="$(sha256sum "$fixture/$database.enc")"
    hash="${hash%% *}"
    [[ "$text" =~ ^\{\"result\":\"passed\",\"database\":\"$database\",\"database_name\":\"smoke_db\",\"artifact_sha256\":\"$hash\",\"object_count\":3,\"duration_seconds\":[0-9]+,\"completed_at\":\"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z\"\}$ ]]
    [[ "$(< "$STATE/output")" == *"Disposable restore drill passed: $evidence"* ]]
  else
    [[ ! -d "$copy/evidence" ]]
  fi
  case "$mode" in
    success|verification)
      if [[ "$database" == mongodb ]]; then
        assert_events $'inspect\nlaunch\nready\ncopy\nrestore\nverify\nremove'
      else
        assert_events $'inspect\nlaunch\nready\nrestore\nverify\nremove'
      fi ;;
    partial) assert_events $'inspect\nlaunch\nremove' ;;
    post-launch)
      if [[ "$database" == mongodb ]]; then assert_events $'inspect\nlaunch\nready\ncopy\nremove'
      else assert_events $'inspect\nlaunch\nready\nrestore\nremove'; fi ;;
    INT|TERM) assert_events $'inspect\nlaunch\nready\nremove' ;;
    regression)
      assert_events $'inspect\nreject-detached-rm\nremove'
      [[ "$(< "$STATE/output")" == *'cannot specify --rm with --detach'* ]] ;;
  esac
  printf 'PASS %s/%s (script exit %s)\n' "$database" "$mode" "$code"
}

for database in mongodb mysql; do
  run_case "$database" success "$script" 0
  run_case "$database" post-launch "$script" 48
  run_case "$database" partial "$script" 47
  if [[ "$database" == mongodb ]]; then verification_code=3; else verification_code=1; fi
  run_case "$database" verification "$script" "$verification_code"
  run_case "$database" INT "$script" 130
  run_case "$database" TERM "$script" 143
done

# Mutation is confined to a scratch copy. Reintroducing the original defect
# must fail the same execution path that passes above, on both backends.
mutant="$copy/scripts/data-protection/restore-drill-mutant.sh"
source_text="$(< "$script")"
mutated_text="${source_text//docker run --detach --network/docker run --detach --rm --network}"
[[ "$mutated_text" != "$source_text" ]]
printf '%s\n' "$mutated_text" > "$mutant"
for database in mongodb mysql; do
  run_case "$database" regression "$mutant" 125
done
printf 'Restore-drill portability smoke checks passed (isolated fake runtime only).\n'
