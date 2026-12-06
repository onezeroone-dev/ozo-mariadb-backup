#!/bin/bash
# build-old-rpm.sh SOURCE OUTDIR: build an older release's RPM, unsigned, as
# OLD.rpm for tests/package/rpm-lifecycle.sh. Run on an Enterprise Linux test
# machine with rpm-build installed; it builds in a private scratch tree and
# never touches /srv/rpmbuild or ~/rpmbuild.
#
# SOURCE is either:
#   - a git commit or tag (when run inside a git clone of this repo), for
#     example v1.0.2; or
#   - a .tar.gz made from one with git archive, for when the test machine has
#     no clone (the lab sync copies no .git). On the workstation:
#       git -c core.autocrlf=false archive --format=tar.gz --prefix=old/ -o old.tar.gz v1.0.2
#     then copy old.tar.gz to the test machine. Keep core.autocrlf=false: Git
#     for Windows otherwise gives CRLF line endings to commits that have no
#     .gitattributes (v1.0.2 has none), and this script refuses such an archive.
# The old commit's own spec is used, with the whole commit as its Source0
# (old releases' build scripts packed only some of its files; the spec copies
# the ones it needs).
#
# Prints the path of each RPM it copies to OUTDIR. Exit status: 0 on success,
# 1 on any failure.
set -euo pipefail

if [[ $# -ne 2 ]]
then
    echo "usage: $0 GIT_REF|ARCHIVE.tar.gz OUTDIR" >&2
    exit 1
fi
source="$1"
outdir="$2"

work="$(mktemp -d "${TMPDIR:-/tmp}/build-old-rpm.XXXXXXXXXX")"
trap 'rm -rf -- "${work}"' EXIT
mkdir -p "${work}/src" "${work}/top/SOURCES" "${work}/top/SPECS"

# Unpack the old commit into work/src
if [[ -f "${source}" ]]
then
    if ! tar -xzf "${source}" -C "${work}/src" --strip-components=1
    then
        echo "$0: ${source} is not a .tar.gz made with git archive" >&2
        exit 1
    fi
elif git rev-parse -q --verify "${source}^{commit}" > /dev/null 2>&1
then
    if ! git -c core.autocrlf=false archive --format=tar "${source}" | tar -xf - -C "${work}/src"
    then
        echo "$0: git archive ${source} failed" >&2
        exit 1
    fi
else
    echo "$0: ${source} is neither a file nor a commit in this git clone" >&2
    exit 1
fi
if [[ ! -f "${work}/src/ozo-mariadb-backup.spec" ]]
then
    echo "$0: no ozo-mariadb-backup.spec in ${source}" >&2
    exit 1
fi
# CRLF files would build a broken package; refuse them
if grep -q $'\r' "${work}/src/ozo-mariadb-backup.spec" "${work}/src/ozo-mariadb-backup.sh"
then
    echo "$0: ${source} has CRLF line endings; make the archive with: git -c core.autocrlf=false archive" >&2
    exit 1
fi

# Repack it as the spec's Source0, NAME-VERSION.tar.gz with a NAME-VERSION/ prefix
name="$(sed -n 's/^Name:[[:space:]]*//p' "${work}/src/ozo-mariadb-backup.spec")"
version="$(sed -n 's/^Version:[[:space:]]*//p' "${work}/src/ozo-mariadb-backup.spec")"
if [[ -z "${name}" || -z "${version}" ]]
then
    echo "$0: can't read Name and Version from the spec" >&2
    exit 1
fi
mv "${work}/src" "${work}/${name}-${version}"
tar -czf "${work}/top/SOURCES/${name}-${version}.tar.gz" -C "${work}" "${name}-${version}"
cp "${work}/${name}-${version}/ozo-mariadb-backup.spec" "${work}/top/SPECS/"

# Build the binary RPM only, quietly
rpmbuild --quiet --define "_topdir ${work}/top" -bb "${work}/top/SPECS/ozo-mariadb-backup.spec" > /dev/null

mkdir -p "${outdir}"
found=0
for rpm in "${work}"/top/RPMS/*/*.rpm
do
    if [[ -f "${rpm}" ]]
    then
        cp -- "${rpm}" "${outdir}/"
        readlink -f -- "${outdir}/$(basename -- "${rpm}")"
        found=1
    fi
done
if (( ! found ))
then
    echo "$0: rpmbuild made no RPM" >&2
    exit 1
fi
