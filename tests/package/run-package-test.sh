#!/bin/bash
# Runs the package test end to end on an Enterprise Linux machine with git,
# rpm-build, rpmlint, setfacl (from the acl package) and podman (the OZO Linux
# Lab AlmaLinux VM): builds the old RPM (build-old-rpm.sh) and the new one
# (ozo-rpmbuild.sh, unsigned, in a scratch tree with a group-writable default
# ACL), then runs rpm-lifecycle.sh in a throwaway container for each image.
#
# Usage: bash tests/package/run-package-test.sh [IMAGE...]
#   IMAGE  default quay.io/almalinuxorg/almalinux:10 and quay.io/almalinuxorg/almalinux:9
# Environment: OZO_MB_OLD_SOURCE, the old release to upgrade from, passed to
# build-old-rpm.sh: a git tag or commit when run in a clone (default v1.0.2),
# or the path of a .tar.gz made with git archive (see build-old-rpm.sh).
# Never run rpm-lifecycle.sh itself on a real machine; this script only runs it
# inside containers. Pulled images are left in place.
# Exit status: 0 when every image passes, 1 when a check fails in any image,
# or the failing command's status when a build fails (rpmlint exits 64).
set -euo pipefail

# Set the test and repository directories
here="$(cd "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "${here}/../.." && pwd)"
# Determine if no images were given
if [[ $# -eq 0 ]]
then
    # No images were given; use AlmaLinux 10 and 9
    set -- quay.io/almalinuxorg/almalinux:10 quay.io/almalinuxorg/almalinux:9
fi

# Create a private scratch directory, removed on exit
work="$(mktemp -d /var/tmp/ozotest-mb-pkg.XXXXXX)"
trap 'rm -rf -- "${work}"' EXIT
mkdir -p -- "${work}/pkgs" "${work}/rpmbuild"
# Give the new RPM's build tree a group-writable default ACL as a regression test; it overrides rpmbuild's umask 022, so 0775 directories like those in 2.0.0 fail rpmlint and rpm-lifecycle.sh
setfacl -d -m u::rwx,g::rwx,o::rx -- "${work}/rpmbuild"

# Set the old release to build (build-old-rpm.sh reads a git ref from the clone it is run in)
old_source="${OZO_MB_OLD_SOURCE:-v1.0.2}"
# Determine if the old release is an archive file
if [[ -f "${old_source}" ]]
then
    # Old release is an archive file; use its absolute path, because build-old-rpm.sh runs from the repository root
    old_source="$(readlink -f -- "${old_source}")"
fi
# Build the old RPM, then the new one unsigned in the scratch tree
old="$(cd "${root}" && bash "${here}/build-old-rpm.sh" "${old_source}" "${work}/old")"
cp -- "${old}" "${work}/pkgs/old.rpm"
OZO_RPMBUILD_TOPDIR="${work}/rpmbuild" OZO_RPMBUILD_NOSIGN=1 bash "${root}/ozo-rpmbuild.sh"
new="$(find "${work}/rpmbuild/RPMS" -name 'ozo-mariadb-backup-*.noarch.rpm')"
cp -- "${new}" "${work}/pkgs/new.rpm"
# Copy the test script to where the containers mount it
cp -- "${here}/rpm-lifecycle.sh" "${work}/t.sh"
chmod 0755 "${work}/t.sh"

# Control variable
fail=0
# Iterate over the images; run the test in a throwaway container for each
for image in "$@"
do
    echo "== ${image}"
    # Determine if the test passes in this image
    if podman run --rm -v "${work}/pkgs:/pkgs:ro,Z" -v "${work}/t.sh:/t.sh:ro,Z" "${image}" /t.sh /pkgs/old.rpm /pkgs/new.rpm
    then
        # Test passes; report it
        echo "== ${image}: PASS"
    else
        # Test fails; report it and set the exit status
        echo "== ${image}: FAIL"
        fail=1
    fi
done
# Exit with 1 if any image failed
exit "${fail}"
