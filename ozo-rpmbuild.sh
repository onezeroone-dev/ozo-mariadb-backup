#!/bin/bash
# Script Name: ozo-rpmbuild.sh
# Description: Builds, lints and signs the ozo-mariadb-backup RPM on an Enterprise Linux build host. Run it from the directory holding the project's files (for example an extracted release tarball; no .git directory is needed).
# Usage      : bash ozo-rpmbuild.sh
# Environment: for test builds only (the defaults are the build hosts' behaviour): OZO_RPMBUILD_TOPDIR, the rpmbuild top directory instead of /srv/rpmbuild, also passed to rpmbuild as %_topdir; OZO_RPMBUILD_SIGN=0 skips "rpm --addsign" (unsigned test build).
# Exit codes : 0 success; non-zero on any failure.
# Copyright  : Copyright (C) 2023-2026 Andy Lievertz
# License    : GNU General Public License, version 2 only (GPL-2.0-only). This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License version 2 as published by the Free Software Foundation. It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the LICENSE file or https://www.gnu.org/licenses/old-licenses/gpl-2.0.html for details.
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail

# Set variables
NAME="ozo-mariadb-backup"
VERSION="1.1.0"
ARCH="noarch"
OSRELE="$(rpm -E '%{rhel}')"
PKRELE="1"
TOPDIR="${OZO_RPMBUILD_TOPDIR:-/srv/rpmbuild}"
SOURCESDIR="$TOPDIR/SOURCES"
SPECSDIR="$TOPDIR/SPECS"
SPECFILE="$NAME.spec"
SPECPATH="$SPECSDIR/$SPECFILE"
TARPATH="$SOURCESDIR/$NAME-$VERSION.tar.gz"
RPMSPATH="$TOPDIR/RPMS"
RPMPATH="$RPMSPATH/$ARCH/$NAME-$VERSION-$PKRELE.el$OSRELE.$ARCH.rpm"
# Pass the build tree to rpmbuild only when it was overridden
RPMBUILD_ARGS=()
# Determine if the build tree was overridden
if [[ -n "${OZO_RPMBUILD_TOPDIR:-}" ]]
then
    # Build tree was overridden; pass it
    RPMBUILD_ARGS=(--define "_topdir $TOPDIR")
fi

# Determine if %{rhel} did not expand to a release number
if [[ ! "$OSRELE" =~ ^[0-9]+$ ]]
then
    # Not an Enterprise Linux build host; report and exit
    echo "This is not an Enterprise Linux build host (rpm -E %{rhel} gave '$OSRELE')." >&2
    exit 1
fi

# Create a private temporary directory (removed on exit) holding NAME-VERSION
STAGE="$(mktemp -d "${TMPDIR:-/var/tmp}/$NAME-build.XXXXXXXXXX")"
trap 'rm -rf -- "$STAGE"' EXIT
TMPDIR_PKG="$STAGE/$NAME-$VERSION"
mkdir -p "$TMPDIR_PKG"

# Copy in file assets
cp ozo-mariadb-backup ozo-mariadb-backup.conf ozo-mariadb-backup.sh LICENSE README.md CHANGELOG.md "$TMPDIR_PKG"

# Create a gzipped tarball in SOURCES, replacing any old one
mkdir -p "$SOURCESDIR" "$SPECSDIR"
rm -f "$TARPATH"
tar cfvz "$TARPATH" -C "$STAGE" "$NAME-$VERSION"

# Copy the spec file to SPECS, replacing any old one
rm -f "$SPECPATH"
cp "$SPECFILE" "$SPECSDIR"

# Lint the spec, then build the source and binary RPMs, then sign
(
    # Run the build tools from the home directory
    cd ~
    rpmlint "$SPECPATH"
    rpmbuild "${RPMBUILD_ARGS[@]}" -bs "$SPECPATH"
    rpmbuild "${RPMBUILD_ARGS[@]}" -bb "$SPECPATH"
    # Determine if signing is wanted
    if [[ "${OZO_RPMBUILD_SIGN:-1}" != 0 ]]
    then
        # Signing is wanted; sign the binary RPM
        rpm --addsign "$RPMPATH"
    fi
)
