# Security policy

## Supported versions
Only the latest release of OZO MariaDB Backup gets security fixes. Versions before 1.1.0 have known security problems that 1.1.0 fixes; see the [change log](CHANGELOG.md).

## Reporting a vulnerability
Please report security problems privately, not in a public issue:

- **Preferred:** use GitHub's private vulnerability reporting: on this repository's **Security** tab, select **Report a vulnerability**.
- **Or by email:** alievertz@onezeroone.dev.

Say which release you used, what you found and how to reproduce it. This is a one-person project maintained in spare time: reports are read and answered as soon as possible, but there's no guaranteed response time, and fixes come with no warranty (see [License](README.md#license)).

## Setting it up safely
The configuration file can hold the backup account's password, and the dump files hold every database, including the password hashes of every database account. Keep both readable by `root` only, as the package and the script set them up, and copy dumps off the server only to places as private as the server itself. See [Configuration](README.md#configuration) and [Upgrading from 1.0.x](README.md#upgrading-from-10x).
