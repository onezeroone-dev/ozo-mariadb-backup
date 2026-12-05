# Status: resume here

Last handoff: 2026-12-04

Onboarding. The project has been read end to end (script, spec, cron file,
config, build script, README) and the agent documentation and an onboarding
plan have been written. No code or project docs have been changed. A first
read shows security problems with the database password (world-readable config
file, password on the command line) and dumps, a failed dump being reported as
success, and a config file that an RPM upgrade overwrites. These are
preliminary findings in the plan, to confirm in the M2 review. There is no
automated test suite (critical under the testing standard).

## Blocker

None for reading and review. Linting and testing need a Linux environment with
`shellcheck`, `bats`, `rpmlint`, `rpmbuild` and a MariaDB server; none is
installed on the workstation (see KNOWLEDGE.md). The human needs to choose
where these run.

## Next steps

1. Ask the human to review and approve
   [plans/ozo-mariadb-backup-onboarding-plan-1.md](plans/ozo-mariadb-backup-onboarding-plan-1.md).
   If they want changes, write variant 2.
2. Because of the password findings, ask the human now whether any live
   server runs this package, and if so suggest (don't do) `chmod 600
   /etc/ozo-mariadb-backup.conf` and checking the mode of `/var/lib/mysql-dump`
   as an interim step. Also warn that the next RPM upgrade replaces the config.
3. Ask where linting and tests should run (plan section 4.3). Don't install
   anything on the workstation or WSL without the human's yes.
4. Start M2 per plan section 2: `shellcheck -s bash ozo-mariadb-backup.sh
   ozo-rpmbuild.sh`, `rpmlint ozo-mariadb-backup.spec`, confirm or reject each
   preliminary finding, and write the review grouped must fix / should fix /
   consider. Bring in PaulBlart for credentials (plan section 2.4).

## Done but unverified

- Nothing executable was changed. Preliminary findings come from reading; none
  has been reproduced against a MariaDB server yet.

## Open questions

- Where should lint and tests run (VM, container or WSL)?
- Is the package deployed on live servers today (see next step 2)?
- Should the script authenticate as root over the Unix socket (no stored
  password at all), or keep a dedicated `mysql-backup` user with an option file?
- MariaDB only, or MySQL too? The service check is hard-coded to `mariadb`.
- **Linux lab VM (forthcoming):** the human plans to set up a Hyper-V VM running Linny's recommended distribution, as a place to build, lint and test Linux work, much like the Windows lab VMs. Before relying on it, check with the human whether it's available. (Noted 2026-12-04.)
