#!/bin/sh
# Build zeron/<package> with abuild. Runs as root inside an alpine container
# with the repository mounted read-only at /src and a scratch directory at
# /work. Built packages end up in /work/packages.
#
# If .github/scripts/verify/<package>.sh exists it is run afterwards, as the
# build user, from the package directory (built trees are kept in ./pkg).

set -eu

pkg="$1"

apk upgrade --no-cache
apk add --no-cache alpine-sdk sudo

adduser -D builder
addgroup builder abuild
echo 'builder ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/builder
mkdir -p /var/cache/distfiles
chmod 777 /var/cache/distfiles

mkdir -p /work/zeron /work/packages
rm -rf "/work/zeron/$pkg"
cp -a "/src/zeron/$pkg" /work/zeron/
chown -R builder:builder /work

# Throw-away key: CI packages are for testing only.
su builder -c 'PACKAGER="CI <ci@localhost>" abuild-keygen -a -i -n'

# -K keeps pkg/ so the verify script can inspect what was packaged.
su builder -c "cd /work/zeron/$pkg && SOURCE_DATE_EPOCH='${SOURCE_DATE_EPOCH:-}' REPODEST=/work/packages abuild -r -K"

verify="/src/.github/scripts/verify/$pkg.sh"
if [ -f "$verify" ]; then
	echo ">>> verifying $pkg"
	su builder -c "cd /work/zeron/$pkg && sh $verify"
fi
