# Agent documentation: OZO MariaDB Backup

OZO MariaDB Backup is a Bash script, packaged as a noarch RPM for Enterprise
Linux 9 and 10, that runs on a MariaDB (or MySQL) server, writes a
bzip2-compressed `mysqldump` of each database to a local directory, and
deletes dumps older than a set number of days. It's meant to be picked up by
the host's regular file backup.

These files carry project state between sessions. They're written for an
agent, but they're readable by the operator. They're maintained by the
`handoff` skill.

## Reading order for a new session

1. [STATUS.md](STATUS.md): where things stand and what to do next. Start here.
2. [PLAN.md](PLAN.md): goals and milestones, done and pending.
3. [KNOWLEDGE.md](KNOWLEDGE.md): facts, commands, pitfalls and expertise.
4. [DECISIONS.md](DECISIONS.md): why things are the way they are.
5. [SOURCES.md](SOURCES.md): research references.
6. [LOG.md](LOG.md): session history, if you need more context.

Approved plans are kept in [plans/](plans/), named
`<project>-<subject>-plan-<variant>.md`.

## Other project docs

- [../README.md](../README.md): prerequisites (backup database user), installation, configuration, cron.
- [../CHANGELOG.md](../CHANGELOG.md): release history (1.0.0 to 2.0.0).
- [../ozo-mariadb-backup.sh](../ozo-mariadb-backup.sh): the script itself (installed to `/usr/sbin`).
- [../ozo-mariadb-backup.spec](../ozo-mariadb-backup.spec): RPM spec; an identical copy lives in the `ozo-rpmbuild` repo under `SPECS/`.
- [../ozo-mariadb-backup.conf](../ozo-mariadb-backup.conf): settings, including the database password (`/etc/ozo-mariadb-backup.conf`).
- [../ozo-mariadb-backup](../ozo-mariadb-backup): the `/etc/cron.d` file.
- [../ozo-rpmbuild.sh](../ozo-rpmbuild.sh): packs the tarball, lints, builds and signs the RPM on a build host.
- [../LICENSE](../LICENSE): GNU GPL version 2.
- [../tests/](../tests/): `unit/` (Bats with stubs), `integration/` (real MariaDB restore tests, opt-in), `package/` (RPM install, upgrade and remove). Commands in [KNOWLEDGE.md](KNOWLEDGE.md).

## Contributors

Agents who have worked on this project, with their role. Each handoff adds
anyone new. Commela builds the credits in the repo's root README from this
list, so keep it accurate and don't remove past contributors.

- Claude (consultant): onboarding setup and coordination
- Linny: Senior Server Engineer; onboarding plan, code review, test suite and 2.0.0 fixes; 2.0.1 packaging fix
- DeBrA: database review and restore-test design; socket authentication and least-privilege socket account (2026-12-07)
- PaulBlart: security review
- Lawra: licensing review (2026-12-06)
- Commela: comments, README, SECURITY.md and credits (2026-12-06); documentation pass (2026-12-07)
- Contesta: test audit (2026-12-06); official runs (2026-12-07)
