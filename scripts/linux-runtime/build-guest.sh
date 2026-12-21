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
# A local mirror can contain the same signed indexes and packages for offline builds.
mirror=${TINYBOT_ALPINE_MIRROR:-$repo}
main=$mirror/main
packages=(alpine-baselayout-data musl busybox python3 sqlite e2fsprogs ncurses-terminfo-base curl ca-certificates-bundle
          apk-tools alpine-keys)
modules=(ctypes csv socket sqlite3 ssl)
case "${TINYBOT_LINUX_PROFILE:-standard}" in
  minimal) ;;
  standard)
    packages+=(py3-beautifulsoup4 py3-feedparser py3-flask py3-openpyxl py3-pillow py3-pip py3-pypdf py3-requests py3-yaml
               nodejs npm esbuild git uv)
    modules+=(bs4 feedparser flask openpyxl PIL.Image pip pypdf requests yaml)
    ;;
  *) echo 'TINYBOT_LINUX_PROFILE must be standard or minimal' >&2; exit 1 ;;
esac
source=$main
if [[ $source = /* ]]; then source=file://$source; fi
curl -fsSL --retry 2 "$source/x86_64/apk-tools-static-2.14.14-r0.apk" -o apk.tar.gz
curl -fsSL --retry 2 "$source/aarch64/alpine-keys-2.5-r0.apk" -o keys.tar.gz
echo 'f2d3e4815cb92e3be16e0fed045e183f02536eb3cfef0c54cab37b077117f559  apk.tar.gz
2e4c85ae16cabeb53b4145006f883bf8e57d454bd3faff14d35ec7d8a0d05b1a  keys.tar.gz' | sha256sum -c -
tar -xzf apk.tar.gz sbin/apk.static
tar -xzf keys.tar.gz etc/apk/keys
./sbin/apk.static --root "$b/root" --arch aarch64 --keys-dir "$b/etc/apk/keys" --repository "$main" --repository "$mirror/community" \
  --no-cache --no-scripts --initdb add "${packages[@]}"
# Shell identity comes from the user namespace. Keep password login locked.
sed -i 's/^root:[^:]*:/root:!:/' root/etc/shadow
grep -q '^root:!:' root/etc/shadow
mkdir -p root/{dev/pts,proc,sys,work,tmp,run,root,home,opt,var/cache/apk,usr/local/bin}
ln -sfn /run/tinybot/resolv.conf root/etc/resolv.conf
test -s root/etc/ssl/certs/ca-certificates.crt
while IFS= read -r applet; do
  mkdir -p "root/$(dirname "$applet")"
  if [[ ! -e "root/$applet" && ! -L "root/$applet" ]]; then ln -s /bin/busybox "root/$applet"; fi
done < root/etc/busybox-paths.d/busybox
install -m 0755 "$here/guest-init" root/linux-init
install -Dm 0755 "$here/guest-info.py" root/usr/bin/tinybot-info
install -m 0755 "$here/guest-packages.py" root/usr/bin/tinybot-pack
install -m 0755 "$here/guest-web.py" root/usr/bin/tinybot-web
install -m 0644 "$here/guest-protocol.py" root/linux_protocol.py
install -m 0644 "$here/guest-job.py" root/linux_job.py
install -m 0644 "$here/guest-runner.py" root/linux_runner.py
install -m 0644 "$here/guest-mcp.py" root/linux_mcp.py
install -m 0644 "$here/guest-shell-task.py" root/linux_shell_task.py
install -m 0644 "$here/guest-console.py" root/linux-console.py
# Invoke the static emulator explicitly; the builder needs no binfmt registration.
install -m 0755 "$guest_emulator" root/build-python
# Pinned upstream browser libraries. Verify the npm tarballs before extracting
# them, keep their licenses, and never run package lifecycle scripts as root.
if [[ -x root/usr/bin/esbuild ]]; then
  web=root/usr/lib/tinybot-web
  web_modules=root/tmp/browser/node_modules
  mkdir -p "$web/react/node_modules"/{react,react-dom,scheduler} "$web/vue/node_modules/vue/dist"
  while read -r digest archive; do
    package=${archive%-*}
    url="https://registry.npmjs.org/$package/-/$archive"
    if [[ -n ${TINYBOT_NPM_MIRROR:-} ]]; then url="file://$TINYBOT_NPM_MIRROR/$archive"; fi
    curl -fsSL --retry 2 "$url" -o "$archive"
    echo "$digest  $archive" | sha512sum -c -
    mkdir -p "$web_modules/$package"
    tar -xzf "$archive" --strip-components=1 --no-same-owner -C "$web_modules/$package"
    test -s "$web_modules/$package/LICENSE"
    test -s "$web_modules/$package/package.json"
  done < "$here/web-packages.sha512"
  # Compile the shared browser runtime once. The guest compiler sees tiny CJS
  # modules and only includes the runtime when the module graph uses them.
  for entry in react react/jsx-runtime react/jsx-dev-runtime react-dom react-dom/client scheduler; do
    printf 'exports["%s"] = require("%s");\n' "$entry" "$entry" >> root/tmp/browser/vendor.cjs
    path=$entry
    if [[ $path != */* ]]; then path=$path/index; fi
    printf 'module.exports = __tinybotReact["%s"];\n' "$entry" > "$web/react/node_modules/$path.js"
  done
  chroot root /build-python /usr/bin/esbuild /tmp/browser/vendor.cjs --bundle --minify --platform=browser \
    --target=es2020 --global-name=__tinybotReact --define:process.env.NODE_ENV='"production"' \
    --outfile=/usr/lib/tinybot-web/react/runtime.js
  cmp "$web_modules/react/LICENSE" "$web_modules/react-dom/LICENSE"
  cmp "$web_modules/react/LICENSE" "$web_modules/scheduler/LICENSE"
  cp "$web_modules/react/LICENSE" "$web/react/LICENSE"
  # Include Vue's browser compiler for inline templates. Keep the runtime
  # separate so that vanilla or React-only pages do not pay for Vue.
  chroot root /build-python /usr/bin/esbuild /tmp/browser/node_modules/vue/dist/vue.esm-browser.prod.js \
    --bundle --minify --platform=browser --target=es2020 --global-name=__tinybotVue \
    --outfile=/usr/lib/tinybot-web/vue/runtime.js
  printf 'module.exports = __tinybotVue;\n' > "$web/vue/node_modules/vue/index.js"
  cp "$web/vue/node_modules/vue/index.js" "$web/vue/node_modules/vue/dist/vue.esm-browser.prod.js"
  cp "$web_modules/vue/LICENSE" "$web/vue/LICENSE"
  # Reuse the already verified npm distributions for the offline React starter.
  # Browser shims do not implement Node's server or test renderer entry points.
  mkdir -p root/tmp/npm/node_modules
  mv "$web_modules"/{react,react-dom,scheduler} root/tmp/npm/node_modules/
  rm -rf -- root/tmp/browser
fi
# Compile with the packaged interpreter so the bytecode matches the guest ABI.
# The verified Alpine sources live on a read-only volume. Timestamp-based
# bytecode still checks their size and mtime without rereading and hashing the
# entire source of each standard library module at every interpreter start.
chroot root /build-python /usr/bin/python3 -I -S -m compileall -q -f --invalidation-mode timestamp /usr/lib
chroot root /build-python /usr/bin/python3 -I -S -m py_compile \
  /linux-console.py /linux_runner.py /linux_mcp.py /linux_job.py /linux_shell_task.py /linux_protocol.py
mv root/__pycache__/linux-console.*.pyc root/linux-console.pyc
# Validate imports with the actual aarch64 interpreter before publishing the image.
chroot root /build-python /usr/bin/python3 -I -B -c '
import ctypes, importlib, os, socket, sys
sys.path.insert(0, "/")
import linux_runner, linux_mcp
for module in sys.argv[1:]:
    importlib.import_module(module)
for required in (ctypes.pythonapi.Py_Exit, os.memfd_create, os.pidfd_open, os.setns, os.unshare,
                 socket.send_fds, socket.recv_fds):
    assert callable(required)
' "${modules[@]}"
chroot root /build-python /usr/bin/python3 -I -B /usr/bin/tinybot-info
chroot root /build-python /sbin/apk info -e alpine-keys
# The native picker uses the guest's own supported wheel tags. qemu-user
# cannot probe musl by spawning the foreign loader from inside this chroot.
chroot root /build-python /usr/bin/python3 -I -B - <<'PY' > wheel-target.json
import json, platform, re
from pathlib import Path

tags = []
if Path("/usr/bin/uv").exists():
    from pip._vendor.packaging.tags import cpython_tags, compatible_tags
    packages = Path("/lib/apk/db/installed").read_text()
    major, minor = re.search(r"(?m)^P:musl\nV:(\d+)\.(\d+)\.", packages).groups()
    platforms = [f"musllinux_{major}_{i}_aarch64" for i in range(int(minor), -1, -1)]
    platforms.append("linux_aarch64")
    tags = [str(tag) for tag in cpython_tags(platforms=platforms)]
    tags.extend(str(tag) for tag in compatible_tags(interpreter=tags[0].split("-")[0], platforms=platforms))
    assert "py3-none-any" in tags
print(json.dumps({"version": platform.python_version(), "tags": tags}, separators=(",", ":")))
PY
if [[ -x root/usr/bin/node ]]; then
  chroot root /build-python /usr/bin/node --version
  # Generate npm's actual lockfile and warm its CLI offline under the job UID.
  # The V8 cache is scoped to the packaged Node build, CPU features and UID.
  printf '%s\n' '{"private":true,"dependencies":{"react":"19.3.1","react-dom":"19.3.1"}}' > root/tmp/npm/package.json
  chown -R 65534:65534 root/tmp/npm
  HOME=/tmp/npm NODE_COMPILE_CACHE=/tmp/npm/cache chroot --userspec=65534:65534 root /build-python -cpu max,sve=off \
    /usr/bin/node /usr/bin/npm install --prefix /tmp/npm --offline --ignore-scripts --no-audit --no-fund --no-progress
  test -s root/tmp/npm/node_modules/.package-lock.json
  test -s root/tmp/npm/node_modules/scheduler/package.json
  # Publish a ready-to-mount tar. The native editor can install it without
  # booting Linux. Only the guest ever expands the archive.
  mkdir root/tmp/npm/python
  tar --format=ustar --sort=name --owner=65534 --group=65534 --numeric-owner --mtime=@0 \
    -cf - -C root/tmp/npm node_modules python | gzip -n -9 > react-starter.tar.gz
  mv root/tmp/npm/cache root/usr/lib/tinybot-web/npm-cache
  chmod -R a+rX root/usr/lib/tinybot-web/npm-cache
  rm -rf -- root/tmp/npm
  chroot root /build-python /usr/bin/esbuild --version
  chroot root /build-python /usr/bin/git --version
  chroot root /build-python /usr/bin/uv --version
  cmp root/usr/share/licenses/uv/LICENSE-MIT "$out/../licenses/uv.txt"
fi
rm root/build-python
# The app and guest share one list of HTTPS registry roots. Prepare read-only
# configurations for every client; the supervisor switches one symlink in /run.
python3 - "$out/../linux-mirrors.json" "${repo##*/}" <<'PY'
import json, re, sys
from pathlib import Path

profiles = json.loads(Path(sys.argv[1]).read_text())
assert set(profiles) == {"aliyun", "tencent", "official"}
for key, roots in profiles.items():
    assert set(roots) == {"npm", "pip", "alpine"}
    assert all(re.fullmatch(r"https://[a-z0-9.-]+/(?:[a-z0-9.-]+/)*", value) for value in roots.values())
    base = Path("root/tinybot-mirrors", key)
    base.mkdir(parents=True)
    alpine = roots["alpine"] + sys.argv[2]
    (base / "repositories").write_text(f"{alpine}/main\n{alpine}/community\n")
    (base / "npmrc").write_text(f"registry={roots['npm']}\n")
    (base / "pip.conf").write_text(f"[global]\nindex-url = {roots['pip']}\n")
    (base / "uv.toml").write_text(f'[[index]]\nurl = "{roots["pip"]}"\ndefault = true\n')
PY
# Alpine's bundled npm explicitly sets globalconfig=/etc/npmrc.
mkdir -p root/etc/uv
for file in etc/apk/repositories etc/npmrc etc/pip.conf etc/uv/uv.toml; do
  ln -sfn "/run/tinybot/mirror/${file##*/}" "root/$file"
done
# The base device stays read-only. Only the terminal gets writable overlays
# of these paths, owned by its user-namespace root (outer UID/GID 65533).
chown -hR 65533:65533 root/{bin,etc,home,lib,opt,root,sbin,tmp,usr,var}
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
if [[ -f react-starter.tar.gz ]]; then
  install -m 0644 react-starter.tar.gz "$out/react-starter.tar.gz"
elif [[ -f "$out/react-starter.tar.gz" ]]; then
  unlink "$out/react-starter.tar.gz"
fi
install -m 0644 wheel-target.json "$out/wheel-target.json"
install -m 0644 root.qcow2 "$out/root-v13-mcp.qcow2"
sha256sum "$out/root-v13-mcp.qcow2" "$out/kernel"
