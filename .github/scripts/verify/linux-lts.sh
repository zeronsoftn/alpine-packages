#!/bin/sh
# Check the built linux-lts packages for what shim-review asks of a kernel
# booted by our shim. Runs from zeron/linux-lts after `abuild -r -K`, so the
# package trees are in ./pkg/<subpackage>/.

set -eu

fail=0
err() {
	echo "ERROR: $*" >&2
	fail=1
}

carch="$(apk --print-arch)"

for dev in pkg/linux-*-dev; do
	flavor="${dev#pkg/linux-}"
	flavor="${flavor%-dev}"
	config="$(echo "$dev"/usr/src/linux-headers-*/.config)"
	echo ">>> $flavor ($carch): $config"
	[ -f "$config" ] || { err "$flavor: no .config in $dev"; continue; }

	want="CONFIG_SECURITY_LOCKDOWN_LSM=y CONFIG_SECURITY_LOCKDOWN_LSM_EARLY=y CONFIG_MODULE_SIG=y CONFIG_MODULE_SIG_ALL=y"
	if grep -q '^CONFIG_EFI=y' "$config"; then
		want="$want CONFIG_LOCK_DOWN_IN_EFI_SECURE_BOOT=y"
	fi
	for opt in $want; do
		grep -qx "$opt" "$config" || err "$flavor: $opt is not set"
	done

	# Every module must carry a signature from the ephemeral build key.
	modroot="pkg/linux-$flavor/lib/modules"
	total=0
	unsigned=0
	for ko in $(find "$modroot" -name '*.ko*'); do
		total=$((total + 1))
		case "$ko" in
			*.ko.gz) tail="$(zcat "$ko" | tail -c 28)" ;;
			*.ko.xz) tail="$(xzcat "$ko" | tail -c 28)" ;;
			*.ko.zst) tail="$(zstdcat "$ko" | tail -c 28)" ;;
			*) tail="$(tail -c 28 "$ko")" ;;
		esac
		if [ "$tail" != "~Module signature appended~" ]; then
			unsigned=$((unsigned + 1))
			echo "unsigned module: $ko" >&2
		fi
	done
	echo "    modules: $total, unsigned: $unsigned"
	[ "$total" -gt 0 ] || err "$flavor: no modules found in $modroot"
	[ "$unsigned" -eq 0 ] || err "$flavor: $unsigned unsigned modules"
done

# The ephemeral private key must never be packaged.
leaked="$(find pkg -name 'signing_key.pem' -o -name '*.priv')"
if [ -n "$leaked" ]; then
	err "private key files packaged: $leaked"
fi
if grep -rlI -e '-----BEGIN PRIVATE KEY-----' -e '-----BEGIN RSA PRIVATE KEY-----' pkg/ 2>/dev/null; then
	err "private key material found in the files above"
fi

exit $fail
