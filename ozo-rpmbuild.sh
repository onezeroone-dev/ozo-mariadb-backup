#!/bin/bash
# Script Name: ozo-rpmbuild.sh
# Description: Builds, lints and signs the ozo-mariadb-backup RPM on an Enterprise Linux build host. It works from the directory holding this script and the project's files (for example an extracted release tarball; no .git directory is needed), wherever it is run from.
# Usage      : bash ozo-rpmbuild.sh
# Environment: for test builds only, and unset on the build hosts: OZO_RPMBUILD_TOPDIR, the rpmbuild tree to use instead of /srv/rpmbuild (always passed to rpmbuild as %_topdir, so the build uses the tree this script filled); OZO_RPMBUILD_NOSIGN=1 skips "rpm --addsign" (unsigned test build).
# Exit codes : 0 success; non-zero on any failure.
# Copyright  : Copyright (C) 2023-2026 Andy Lievertz
# License    : GNU General Public License, version 2 only (GPL-2.0-only). This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License version 2 as published by the Free Software Foundation. It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the LICENSE file or https://www.gnu.org/licenses/old-licenses/gpl-2.0.html for details.
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail

# Set variables
NAME="ozo-mariadb-backup"
VERSION="2.0.0"
ARCH="noarch"
OSRELE="$(rpm -E '%{?rhel}')"
DIST="$(rpm -E '%{?dist}')"
PKRELE="1"
TOPDIR="${OZO_RPMBUILD_TOPDIR:-/srv/rpmbuild}"
SOURCESDIR="$TOPDIR/SOURCES"
SPECSDIR="$TOPDIR/SPECS"
SPECFILE="$NAME.spec"
SPECPATH="$SPECSDIR/$SPECFILE"
TARPATH="$SOURCESDIR/$NAME-$VERSION.tar.gz"
RPMSPATH="$TOPDIR/RPMS"
RPMPATH="$RPMSPATH/$ARCH/$NAME-$VERSION-$PKRELE$DIST.$ARCH.rpm"
# Always tell rpmbuild which tree to use, so it builds in the tree this script fills (the build hosts' ~/.rpmmacros sets the same /srv/rpmbuild)
RPMBUILD_ARGS=(--define "_topdir $TOPDIR")

# Work from the directory that holds this script and the project's files
cd "$(dirname -- "${BASH_SOURCE[0]}")"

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
    # Determine if this is a test build that skips signing
    if [[ "${OZO_RPMBUILD_NOSIGN:-0}" == "1" ]]
    then
        # Test build; report and do not sign
        echo "OZO_RPMBUILD_NOSIGN=1: not signing $RPMPATH"
    else
        # Not a test build; sign the binary RPM
        rpm --addsign "$RPMPATH"
    fi
)
