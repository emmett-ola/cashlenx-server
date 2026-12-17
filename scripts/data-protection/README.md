# Database-Level Data Protection

These operator scripts protect the complete selected database, including
migration state. They complement the application JSON export/import features;
they do not replace user-scoped portability or the compensating application
restore path.

## Backup

Configure a repository-local environment file from `.env.example` and a
non-empty, one-line passphrase file that is not committed or stored beside the backup.
The selected database dependency must already be running.

```bash
ENV_FILE=.env scripts/data-protection/backup.sh daily
ENV_FILE=.env scripts/data-protection/backup.sh weekly
ENV_FILE=.env scripts/data-protection/backup.sh monthly
```

The script:

- checks tools, selected database, key file, destination safety, and free space;
- creates a MongoDB archive or consistent MySQL logical dump;
- includes metadata, migration state, and an internal checksum manifest;
- encrypts the package with OpenSSL AES-256-CBC, PBKDF2, SHA-256, and 200,000
  iterations;
- writes the encrypted artifact and external SHA-256 sidecar atomically;
- retains the newest configured 7 daily, 4 weekly, or 12 monthly artifacts; and
- writes a secret-free `status/latest.json` result for scheduler monitoring.

Files are created with owner-only permissions where the host filesystem honors
POSIX modes. Dumps exist as restricted plaintext only in the per-run staging
directory and are removed on normal success, failure, or termination. Protect
the backup root from other host users and investigate any stale `.staging.*`
directory left by an abrupt host or process kill before removing it.

## Scheduled backups

Run the repository scheduler rather than scheduling separate tier commands:

```bash
ENV_FILE=.env bash scripts/data-protection/scheduled-backup.sh
```

`ENV_FILE` selects the same repository-local file for the scheduler and every
`backup.sh` invocation. It reads `TIMEZONE` from that file (default
`Asia/Shanghai`), takes one timezone-local date snapshot, and runs:

1. `daily` every day;
2. `weekly` on Sundays, after daily succeeds;
3. `monthly` on day 1, after all earlier selected tiers succeed.

A Sunday that is also day 1 runs daily, weekly, monthly in that order. The first
failed tier stops the schedule with its original nonzero exit code. A
nonblocking atomic directory lock at `BACKUP_ROOT/.scheduled-backup.lock`
refuses overlapping scheduler invocations, including invocations using different
environment files with the same resolved root. Direct `backup.sh` calls do not
acquire this scheduler lock: do not overlap them with the scheduler. Normal
exit and handled signals release the lock. After SIGKILL or power loss, confirm
no scheduler or backup is running before manually removing an empty stale lock
directory with `rmdir`. No automatic stale-lock stealing is attempted.

### Root systemd installation

The repository owns `cashlenx-backup.service` and `cashlenx-backup.timer` in this
directory. From the actual deployed project directory, run:

```bash
sudo env ENV_FILE=.env bash scripts/data-protection/install-schedule.sh install
sudo systemd-analyze verify /etc/systemd/system/cashlenx-backup.service \
  /etc/systemd/system/cashlenx-backup.timer
systemctl cat cashlenx-backup.service cashlenx-backup.timer
systemd-analyze calendar '*-*-* 03:30:00 Asia/Shanghai'
```

The installer renders the actual absolute project path into `WorkingDirectory`
and `ExecStart`, and the resolved selected environment path into `Environment`.
The oneshot runs as root. Both units are installed in `/etc/systemd/system`,
followed by daemon-reload and idempotent timer enablement. Paths may contain only
ASCII letters, digits, slash, dot, underscore and hyphen; unsupported characters
are explicitly rejected, not interpolated into systemd syntax. Units not marked
as repository-owned and symlink/non-regular unit targets are refused.

**Installation does not start the timer or run a backup.** After reviewing the
rendered units, destination, passphrase-file access and local database readiness,
explicitly activate the timer:

```bash
sudo systemctl start cashlenx-backup.timer
systemctl list-timers --all cashlenx-backup.timer
systemctl status cashlenx-backup.timer --no-pager
```

The timer uses `OnCalendar=*-*-* 03:30:00 Asia/Shanghai` and `Persistent=true`.
Starting it can immediately run a missed persistent event. Its firing timezone
is fixed; tier selection uses the environment file's `TIMEZONE`. Keep that set
to `Asia/Shanghai` when the same calendar policy is desired. Persistent catch-up
runs tiers for the current date, not a replay of each missed date. Installation
on an already active timer does not intentionally start or restart it; arrange
a quiet installation window if an existing event is imminent.

For an explicitly authorized manual verification run (creates real backups):

```bash
sudo env ENV_FILE=.env bash scripts/data-protection/scheduled-backup.sh
sudo systemctl status cashlenx-backup.service --no-pager
sudo journalctl -u cashlenx-backup.service -n 50 --no-pager
```

Inspect the created tier artifacts, `.sha256` sidecars and
`BACKUP_ROOT/status/latest.json`. A manual scheduler run does not update systemd
service status; use service status/journal for timer-triggered runs. Keep output
bounded and never print the selected environment or passphrase file.

To roll back scheduling without deleting backups or changing the environment:

```bash
sudo bash scripts/data-protection/install-schedule.sh uninstall
```

Uninstall disables/stops the timer, removes owned units and reloads systemd. It
does not terminate a running backup service. Installation failure restores prior
unit files and timer enablement on a best-effort basis; inspect systemctl if
rollback reports errors. No off-node copy or notification delivery is added.

### Isolated schedule checks

```bash
bash test/scripts/data-protection-schedule-smoke.sh
```

The deterministic smoke uses isolated script copies, a stub backup and clock,
and scratch-only installer destinations with stub root identity and systemctl.
There are no production clock, backup-command or systemd-path override keys.
The check does not access a database, container runtime, real systemd or network.

## Disposable restore drill

```bash
ENV_FILE=.env scripts/data-protection/restore-drill.sh \
  backups/daily/cashlenx-mongodb-YYYYMMDDTHHMMSSZ.tar.gz.enc
```

The drill verifies the external checksum, decrypts the package, rejects unsafe
archive paths, verifies the internal manifest, starts an unnetworked disposable
database container, restores the dump, verifies database objects and migration
state, writes secret-free JSON evidence, and removes the container and temporary
plaintext on exit. The configured database image must already exist locally.

The drill never connects to or mutates the configured source database. Run it
quarterly and after changing database versions, migration runners, backup
scripts, encryption settings, or storage tooling. After enabling this schedule,
select a newly created encrypted artifact under the configured `BACKUP_ROOT`
and pass its absolute path to the same command with the same `ENV_FILE`. Keep
the `.sha256` sidecar beside it and verify the resulting JSON evidence under
`RESTORE_DRILL_EVIDENCE_DIR` (default `BACKUP_ROOT/restore-drills`). Do not use a
production restore as a schedule test.

## Failure behavior

- A capacity failure occurs before the database dump begins.
- Dump, encryption, checksum, or atomic-write failure leaves no completed
  artifact and does not prune prior backups.
- A missing checksum, checksum mismatch, wrong key, corrupt payload, unsafe
  archive path, missing migration state, or empty restore fails the drill.
- Retention only removes matching completed artifacts inside the resolved tier
  directory after a new encrypted artifact succeeds.
- A production restore is not automated here. It requires an environment-
  specific recovery plan, compatibility review, verified backup, rollback
  readiness, and explicit authorization before production data is touched.
