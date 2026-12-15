#!/usr/bin/env bash
# Build the read-only aarch64 Alpine image on x86_64 Linux.
set -euo pipefail
if (( EUID != 0 )); then
  echo 'Build the guest as root in a Linux build container or with sudo to preserve APK file ownership.' >&2
  exit 1
fi
guest_emulator=$(command -v qemu-aarch64-static) || {
  echo 'Install qemu-user-static to compile the guest Python helpers.' >&2
  exit 1
}
here=$(cd "$(dirname "$0")" && pwd)
out="$here/../../entry/src/main/resources/rawfile/linux"
b=$(mktemp -d)
trap 'rm -rf -- "$b"' EXIT
mkdir -p "$out" "$b/root" "$b/keys"
cd "$b"
repo=https://dl-cdn.alpinelinux.org/alpine/v3.22
main=$repo/main
packages=(alpine-baselayout-data musl busybox python3 sqlite e2fsprogs ncurses-terminfo-base curl ca-certificates-bundle)
modules=(ctypes csv socket sqlite3 ssl)
case "${TINYBOT_LINUX_PROFILE:-standard}" in
  minimal) ;;
  standard)
    packages+=(py3-beautifulsoup4 py3-feedparser py3-flask py3-openpyxl py3-pillow py3-pip py3-pypdf py3-requests py3-yaml)
    modules+=(bs4 feedparser flask openpyxl PIL.Image pip pypdf requests yaml)
    ;;
  *) echo 'TINYBOT_LINUX_PROFILE must be standard or minimal' >&2; exit 1 ;;
esac
curl -fsSL --retry 2 "$main/x86_64/apk-tools-static-2.14.14-r0.apk" -o apk.tar.gz
curl -fsSL --retry 2 "$main/aarch64/alpine-keys-2.5-r0.apk" -o keys.tar.gz
echo 'f2d3e4815cb92e3be16e0fed045e183f02536eb3cfef0c54cab37b077117f559  apk.tar.gz
2e4c85ae16cabeb53b4145006f883bf8e57d454bd3faff14d35ec7d8a0d05b1a  keys.tar.gz' | sha256sum -c -
tar -xzf apk.tar.gz sbin/apk.static
tar -xzf keys.tar.gz etc/apk/keys
./sbin/apk.static --root "$b/root" --arch aarch64 --keys-dir "$b/etc/apk/keys" --repository "$main" --repository "$repo/community" \
  --no-cache --no-scripts --initdb add "${packages[@]}"
# Shell identity comes from the user namespace. Keep password login locked.
sed -i 's/^root:[^:]*:/root:!:/' root/etc/shadow
grep -q '^root:!:' root/etc/shadow
mkdir -p root/{dev/pts,proc,sys,work,tmp,run}
ln -sfn /run/tinybot/resolv.conf root/etc/resolv.conf
test -s root/etc/ssl/certs/ca-certificates.crt
while IFS= read -r applet; do
  mkdir -p "root/$(dirname "$applet")"
  if [[ ! -e "root/$applet" && ! -L "root/$applet" ]]; then ln -s /bin/busybox "root/$applet"; fi
done < root/etc/busybox-paths.d/busybox
install -m 0755 "$here/guest-init" root/linux-init
install -Dm 0755 "$here/guest-info.py" root/usr/bin/tinybot-info
install -m 0644 "$here/guest-protocol.py" root/linux_protocol.py
install -m 0644 "$here/guest-job.py" root/linux_job.py
install -m 0644 "$here/guest-runner.py" root/linux_runner.py
install -m 0644 "$here/guest-shell-task.py" root/linux_shell_task.py
install -m 0644 "$here/guest-console.py" root/linux-console.py
# Compile with the packaged interpreter so the bytecode matches the guest ABI.
# Invoke the static emulator explicitly; the builder needs no binfmt registration.
install -m 0755 "$guest_emulator" root/build-python
# The verified Alpine sources live on a read-only volume. Timestamp-based
# bytecode still checks their size and mtime without rereading and hashing the
# entire source of each standard library module at every interpreter start.
chroot root /build-python /usr/bin/python3 -I -S -m compileall -q -f --invalidation-mode timestamp /usr/lib
chroot root /build-python /usr/bin/python3 -I -S -m py_compile \
  /linux-console.py /linux_runner.py /linux_job.py /linux_shell_task.py /linux_protocol.py
mv root/__pycache__/linux-console.*.pyc root/linux-console.pyc
# Validate imports with the actual aarch64 interpreter before publishing the image.
chroot root /build-python /usr/bin/python3 -I -B -c '
import ctypes, importlib, os, socket, sys
sys.path.insert(0, "/")
import linux_runner
for module in sys.argv[1:]:
    importlib.import_module(module)
for required in (ctypes.pythonapi.Py_Exit, os.memfd_create, os.pidfd_open, os.setns, os.unshare,
                 socket.send_fds, socket.recv_fds):
    assert callable(required)
' "${modules[@]}"
chroot root /build-python /usr/bin/python3 -I -B /usr/bin/tinybot-info
rm root/build-python
used=$(du -sm root | cut -f1)
truncate -s "$((used + used / 4 + 48))M" root.ext4
mke2fs -q -F -t ext4 -d root -E root_owner=0:0 root.ext4
qemu-img convert -f raw -O qcow2 -c root.ext4 root.qcow2
kernel_sha=914e3d790e191c17e7e1a845418c1deaede5bff318eb69754382f6deadd156f5
if [[ ! -f "$out/kernel" ]] || ! echo "$kernel_sha  $out/kernel" | sha256sum --check --status; then
  curl -fsSL --retry 2 https://github.com/harmoninux/linux-config/releases/download/kernel-20260228/kernel_aarch64 -o kernel
  echo "$kernel_sha  kernel" | sha256sum -c -
  install -m 0644 kernel "$out/kernel"
fi
install -m 0644 root.qcow2 "$out/root-v9-fast.qcow2"
sha256sum "$out/root-v9-fast.qcow2" "$out/kernel"
