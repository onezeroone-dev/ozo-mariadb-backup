# Decisions

Append-only. Newest at the bottom. To change a decision, add a new entry that
supersedes the old one, and note that in the old entry.

## D1: Work on branch development for onboarding (2026-12-04)

- **Decision:** Onboarding work (agent documentation, plan, later review and
  test work) happens on the `development` branch, not on `main`.
- **Alternatives:** Working on `main`; a per-task feature branch.
- **Why:** Decided by the human on 2026-12-04. It keeps `main` matching what
  has been packaged and released while the team gets to know the project; the
  human squash-merges into `main` when ready.
- **Revisit if:** The human sets a different branching convention for this repo.

## D2: Review, failing tests and fixes in one cycle (2026-12-06)

- **Decision:** The human approved onboarding plan variant 1 (`plans/ozo-mariadb-backup-onboarding-plan-1.md`). The team reviews, writes tests that fail on today's
  bugs, and fixes them in the same development cycle, working independently
  without waiting for the human to read the review first. Version bumps:
  +0.0.1 for fixes only, +0.1.0 if backwards-compatible features are added.
  All work goes to the published `development` branch, so any change can be
  rolled back from git history (the cycle started at `a7a7cfe`).
- **Alternatives:** Review only, with fixes after the human reads the findings
  (the plan's original wording).
- **Why:** Decided by the human on 2026-12-06. No live deployments exist (the
  human, 2026-12-06), so fixes carry no risk to running systems and no
  interim stopgaps are needed.
- **Revisit if:** A fix changes what operators see in a way the human hasn't
  approved; raise it rather than shipping it.
- **Note (2026-12-07):** For this cycle's release, the version-bump rule is
  overridden by D9: the release is 2.0.0, not 1.1.0.

## D3: Compatible choices on DeBrA's operator-visible findings (2026-12-06)

- **Decision (the consultant, under D2's "best educated guess"):**
  - The privilege preflight (DeBrA M1) **warns** and names the `GRANT` to run;
    it doesn't fail the run. Dumps still go ahead.
  - `--flush-logs` (DeBrA S2) **stays**, so binlog rotation at backup time
    is unchanged.
  - Password authentication stays the default; socket authentication and an
    operator-managed option file are opt-in settings (DeBrA M4 modes 2 and 3).
    New settings make this a minor version bump.
- **Alternatives:** fail on missing privileges; drop `--flush-logs`; make
  socket authentication the default for new installs (DeBrA's preference).
- **Why:** Backwards compatibility. Each alternative changes what existing
  operators see, and the human hasn't approved that.
- **Revisit if:** The human prefers any alternative; each one is a small change.
- **Confirmed:** The human reviewed and approved these choices on 2026-12-06.
- **Partly superseded by D6 (2026-12-07):** socket authentication is now the
  default for new installations; the other two choices stand.
- **Note (2026-12-07):** The minor version bump above is superseded by D9:
  the release is 2.0.0.

## D4: Linny's compatibility calls in the 1.1.0 fixes (2026-12-06)

- **Decision (Linny, under D2's best judgement):**
  - `--events` is passed only when the account has global `EVENT`; without
    it `mariadb-dump` fails every dump (verified), so unconditional
    `--events` would break 1.0.x installs on the old grant.
  - An existing dump directory open to other users is **warned about, not
    chmod'ed** (it may be a shared directory); dump files themselves are
    always made 0600.
  - An invalid `MARIADB_DUMP_KEEP_DAYS` still dumps, deletes nothing and
    exits 1 (1.0.2 dumped and silently skipped retention).
  - The config is refused if not owned by the running user (root) or if
    others can write to it; readable by others is only a warning (the
    `%post` fixes the mode on upgrade).
  - Database names containing `/` or a control character are refused (err,
    exit 1); names starting with `-` are dumped, after `--`.
  - The log tag `OZO MariaDB Backup` is unchanged even though journald can't
    index it; the README documents `journalctl SYSLOG_FACILITY=16`.
- **Alternatives:** PaulBlart's `chmod 0700` of the directory; failing the
  whole run on a bad `KEEP_DAYS`; a new log tag.
- **Why:** Each alternative changes something operators see or rely on.
- **Revisit if:** The human prefers an alternative; each is a small change.
- **Partly superseded by D7 (2026-12-07):** an open dump directory is now
  made 0700. The other calls stand.
- **Note (2026-12-07):** The "1.1.0 fixes" in this entry's title ship as
  2.0.0 (D9).

## D5: Log tag `ozo-mariadb-backup` instead of `OZO MariaDB Backup` (2026-12-07)

- **Decision:** The syslog tag is the package name, `ozo-mariadb-backup`. Message texts
  are unchanged.
- **Alternatives:** Keep the old tag and document `journalctl -g` (the
  2026-12-06 state).
- **Why:** Decided by the human on 2026-12-07, for all four OZO Systems
  Automation tools. The old tag contains a space, so journald never set
  `SYSLOG_IDENTIFIER` and `journalctl -t` could never find the messages.
  No live deployments exist, so no operator filters break; the CHANGELOG
  and README still tell operators to update searches for the old tag.
  Folded into the unreleased version on `development`.
- **Revisit if:** Never expected; a further rename would break filters.

## D6: Socket authentication by default for new installations (2026-12-07)

- **Decision:** Decided by the human on 2026-12-07 ("DeBrA may have a
  point"); details by DeBrA. The shipped configuration sets
  `MARIADB_DUMP_AUTH="socket"`. Password authentication stays as an option.
  Meaning of each value:
  - `MARIADB_DUMP_OPTION_FILE` set: option-file mode (unchanged); `AUTH` must
    be unset, empty or `password`.
  - `password`: `MARIADB_DUMP_USER` and `MARIADB_DUMP_PASS`, both required.
  - `socket`: Unix socket as `MARIADB_DUMP_SOCKET_USER` (new, default
    `root`), no password; the temporary option file forces
    `protocol=socket` and copies only `socket=` from the system client
    settings (not host, port or protocol). A leftover `MARIADB_DUMP_PASS` is
    a warning (unused secret), never written anywhere.
  - Unset or empty: `password` if `MARIADB_DUMP_USER` or `MARIADB_DUMP_PASS`
    is non-empty (every 1.0.x configuration sets both, and the config is
    `%config(noreplace)`, so upgrades keep password auth with no edits);
    `socket` otherwise.
  - Anything else: refused, exit 1 (unchanged).
- **Alternatives:** Unset meaning `socket` always (breaks every upgraded
  1.0.x config); unset meaning `password` always (new installs then depend on
  the shipped line alone, and a config with no credentials fails where socket
  would work); reusing `MARIADB_DUMP_USER` as the socket account (an operator
  switching to socket with the old `mysql-backup` line left in would get
  error 1698 and a confusing log).
- **Why:** Socket auth stores no secret, and OS root can already read the
  data files, so DB root over the socket widens nothing. The new
  `MARIADB_DUMP_SOCKET_USER` gives least privilege where the server allows
  it: `IDENTIFIED VIA unix_socket AS 'root'` works from MariaDB 11.6
  (**Verified** 11.8.9, test 15e; **Verified** refused with 1698 on 10.11.19;
  KB: "From MariaDB 11.6: When an authentication string is defined, the Unix
  user name is compared only with that string"). MySQL's `auth_socket`
  supports `AS` (MySQL 8.4 manual; untested). An unedited 1.0.2 config
  (placeholder password, so it never worked) is replaced on upgrade by the
  new socket default.
- **Revisit if:** A target platform's `root@localhost` doesn't allow
  unix_socket (MariaDB before 10.4, MySQL on EL), or the human wants the
  least-privilege account as the documented default once EL ships 11.6+.

## D7: An open dump directory is made 0700 (2026-12-07)

- **Decision:** Decided by the human on 2026-12-07; supersedes D4's
  warning-only for the dump directory. An existing `MARIADB_DUMP_DIR` with
  any group or other bits is `chmod 0700`'d and a **warning** says so
  ("was accessible to other users (mode M); changed it to mode 0700").
  DeBrA's safety guard: it's left alone, with a warning, if it has the
  sticky bit or holds anything other than `*-mysqldump.sql*` files and
  `lost+found` (a misconfigured `MARIADB_DUMP_DIR=/var/lib` or `/srv` must
  never be chmod'ed). A failed chmod is a warning and the run continues:
  the dump files are 0600 either way.
- **Alternatives:** Unconditional chmod (could lock services out of a shared
  or system directory); failing the run when chmod fails (loses a night's
  backups over directory metadata).
- **Why:** The human chose to close the directory; the guard keeps D4's
  original worry (a shared directory) from turning into an outage.
- **Revisit if:** The human wants the chmod unconditional or the guard
  widened (for example to ignore other file names).

## D8: flock against overlapping runs (2026-12-07)

- **Decision:** Decided by the human on 2026-12-07. `main` takes
  `flock -n` on fd 9 of `/run/lock/ozo-mariadb-backup.lock` (override
  `OZO_MARIADB_BACKUP_LOCKFILE`, for tests) before the work directory is
  made. A second run logs at err "Another OZO MariaDB Backup run is in
  progress (lock ... is held); not starting." and exits 1; a missing
  `flock` or an unopenable lock file also exit 1. Same pattern and path
  family as ozo-rdiff-backup (`/run/lock/...`); the spec requires
  `/usr/bin/flock` by path, as ozo-znap-and-zhip does (util-linux-core on
  EL10, **Verified**; EL9 not checked, which is why the path is required).
- **Alternatives:** Waiting for the lock (`flock -w`); a PID file.
- **Why:** Overlapping runs would dump the same databases twice and race
  over retention; the house tools already lock.
- **Revisit if:** A systemd timer replaces cron (it never overlaps a running
  unit).

## D9: Release as 2.0.0 (2026-12-07)

- **Decision:** The next release is **2.0.0**, replacing the unreleased
  1.1.0 everywhere (README, CHANGELOG, SECURITY.md, spec, `ozo-rpmbuild.sh`,
  script header). 1.1.0 never shipped, so it gets no entry of its own; 1.0.2
  stays as the last released version. Decided by the human on 2026-12-07,
  for all four OZO Systems Automation tools. This is a deliberate
  major-version signal, which the global versioning rule allows, not a
  breaking change: existing configurations still work.
- **Alternatives:** 1.1.0, as the minor rule gives for backwards-compatible
  new settings (D2, D3).
- **Why:** In the human's words, to err on the side of caution about possible
  live deployments given the volume of changes, and because it's "fitting,
  since they can also be considered the first 'Andy + Claude' versions". The
  CHANGELOG entry and the README's upgrade note each say in one sentence that
  2.0.0 marks a large reworking and that existing configurations keep
  working, so operators aren't alarmed.
- **Revisit if:** Never expected for this release; later releases go back to
  the patch and minor rules.

## D10: Keep DeBrA's two additions (2026-12-07)

- **Decision (the human, 2026-12-07):** keep `MARIADB_DUMP_SOCKET_USER`
  (D6) and the guard that skips the 0700 chmod of a dump directory that
  looks shared (D7). In the human's words: "great additions; I appreciate
  the ingenuity."
- **Alternatives:** drop the setting (socket mode as database root only);
  make the chmod unconditional.
- **Why:** a dedicated socket account only works on MariaDB 11.6+ and
  MySQL; a mistaken `MARIADB_DUMP_DIR=/srv` must never be chmod'ed.
- **Revisit if:** EL ships MariaDB 11.6+, so the README can recommend the
  least-privilege account by default.

## D11: %defattr 0755 and lint the built RPM; release as 2.0.1 (2026-12-07)

- **Decision (the human, 2026-12-07):** add `%defattr(-,root,root,0755)` as
  the first line of `%files` (the team standard in
  `claude/knowledge/linux-pitfalls.md`), lint the built RPM as well as the
  spec in `ozo-rpmbuild.sh`, and release as 2.0.1.
- **Alternatives:** remove the build hosts' default ACL (rejected: the
  human keeps it so the `rpmbuild` group shares the tree); leave it as a
  later hardening (rejected once the published RPM was shown to have 0775
  directories).
- **Why:** a package's modes shouldn't depend on the host that built it,
  and linting only the spec can't see directory modes.
- **Revisit if:** the package ever needs a group-writable directory (give
  it an explicit `%attr`).

