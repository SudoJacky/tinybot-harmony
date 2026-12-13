# Linux tool for Tinybot Harmony

`run_linux` boots an ARM64 Alpine guest using QEMU's TCG interpreter (TCI). The shipped native library interprets translated guest instructions. The loader accepts only the TCI library. The agent can select this tool through the existing code calculation capability when the current ABI includes the runtime. Global read-only mode removes it from the catalog.

## Build the optional assets

Use an x86-64 Linux build host or WSL. The engine build uses the HarmonyOS native SDK sysroot and libraries with the host's Clang, LLD, LLVM utilities, GCC, make, patch, pkg-config, Python, Meson and Ninja. The guest build requires curl, tar, e2fsprogs, qemu-img and `qemu-aarch64-static` from `qemu-user-static`. It uses the guest’s own Python to compile bytecode before packaging. Run the guest step as root in a build container or via sudo so apk can restore package ownership. Allow access to the upstream source archives and Alpine package mirror.

```sh
export OHOS_NDK=/path/to/openharmony/native
bash scripts/linux-runtime/build-engine.sh aarch64
bash scripts/linux-runtime/build-engine.sh x86_64
sudo bash scripts/linux-runtime/build-guest.sh
```

The second engine is for x86-64 emulators. The scripts stage the libraries under `entry/libs/<ABI>/` and the kernel and `root-v7-files.qcow2` under `entry/src/main/resources/rawfile/linux/`. The engine and guest both use a dedicated virtio serial port for terminal traffic. Rebuild the guest image after editing its scripts. For networking, rebuild the engine and the guest image together. When upgrading from the UART transport, rebuild both engine ABIs and the guest image before packaging. Build the entry HAP with the project's normal DevEco SDK and local signing configuration. A clean checkout builds the existing QuickJS tool without those assets. The engine build cache defaults to `~/tinybot-tci-build` and can be moved with `TCI_BUILD_DIR`.

The engine script pins the [HiSH QEMU fork](https://github.com/harmoninux/qemu/tree/50ce7096eb6b338bee88a0960c543f93f1b16959) and checks that TCI and statically linked libslirp are enabled. The guest script verifies the [HiSH kernel release](https://github.com/harmoninux/linux-config/releases/tag/kernel-20260228) and installs signed packages from Alpine v3.22. Patch versions can change within that repository. For redistribution, retain the matching sources, build configuration and license notices for the kernel, emulator and packages.

## Run and verify

On the Linux build host, run `python3 scripts/linux-runtime/test-guest-console.py` to check terminal editing state and bounded pipe capture. Run `node scripts/test-linux-console.cjs` to check fragmented serial frames and the terminal's binary output bridge.

In a chat with code calculation enabled, ask Tinybot to use `run_linux` to query a SQLite database from its private workspace. To run the example below, set `language` to `shell`, `inputPath` to `items.db`, and `outputPath` to `summary.csv`.

```sh
sqlite3 -header -csv input 'select sum(n) as total from items' > output
```

The tool also accepts Python source. It reports the program's exit code and separate stdout and stderr, capped at 16 KiB each. In the shared shell, the terminal shows output as it arrives. Excess output is drained without filling the guest filesystem. A nonzero exit reaches the agent as a failed tool result. The singular `inputPath` and `outputPath` use `/work/input` and `/work/output`. For a batch, use `inputPaths` or `outputPaths` instead of the corresponding singular field. For example, `inputPaths: ["raw/a.csv", "raw/b.csv"]` and `outputPaths: ["report.csv", "stats/count.txt"]` expose the inputs at `/work/inputs/raw/` and create output directories under `/work/outputs/`. Write both requested files there. Only declared regular files are collected. File names are relative to the private workspace, with up to 24 paths and 128 MiB in each direction, subject to available storage. The host streams binary data, refuses overwrites and rolls back staged outputs if publication fails. Rebuild the v7 image and remove earlier generated guest images from the packaging directory before running the new host. The guest has a read-only root and defaults to offline mode. The shared shell starts as root in its own user and mount namespaces. Workspace-mode jobs run as an unprivileged user. Each tool call has its own receipt.

In Settings → Tools and permissions → Sandbox management, choose a 30, 60, 120 or 300 second execution timeout. Up to 16 workspace tasks can wait for the shared job channel. Waiting does not consume the execution timeout. Cancelling a queued task removes just that task. Explicit terminal commands are never deferred to a different shell state. Guest RAM can be set to 192, 256 or 384 MiB or an integer from 192 MiB to half of the device's physical RAM. Run a warm-up manually or opt in to warm-up when the app opens. **Run self-test** checks the unprivileged working directory and queries an in-memory SQLite database with Python, without loading user files. The displayed time excludes guest startup. Startup has a separate duration in task history. Warm-up starts the app’s single Linux guest and its interactive shell in the background. With startup warm-up enabled, the guest also loads the shared-shell command handler before it reports ready. On-demand use starts the same guest on first access and loads the handler with the first shell tool call. Phones embed it in the app process, while tablets and 2-in-1 devices use one managed native child. Memory changes take effect after relaunch. Disabling Linux pauses the guest.

**Allow sandbox network access** in Sandbox management enables outbound IPv4 through QEMU user-mode NAT. The terminal and `run_linux` share that access, including host-reachable LAN endpoints. A guest started offline needs an app restart to attach the network adapter. In a guest started with networking enabled, the switch disconnects or reconnects the adapter in place. Test DNS and HTTPS from the terminal with `curl --fail --max-time 15 https://example.com/`. Use the switch to disconnect it and repeat the same request to verify that it fails.

Enable the persistent directory for the active project to save regular files and directories in `/work/project` after successful jobs. Use the system folder picker to attach local folders to the active project or conversation. Each workspace-mode task receives fresh read-only snapshots under `/work/mounts/<name>`. Directory data is streamed through sparse disks, so available device storage determines capacity. The workspace import and export permissions also apply to these features.

Open the Linux Console from the browser launcher or the **Open terminal** button in Sandbox management. Copy uses the selection when present and otherwise copies the visible terminal screen. Scroll up to read history and tap the down arrow to return to live output. It connects to the app’s persistent sandbox root shell. Navigating away, disconnecting the view, or backgrounding the app preserves the working directory, environment and running commands while the app process lives. Typing `exit` starts a new shell in the same guest. By default, each tool call runs unprivileged in a fresh working directory and PID namespace in the same guest. It cannot change the live shell’s directory or variables. For explicit `session: "terminal"` requests, the app asks for one-time confirmation even in automatic mode. Shell source then runs in the live shell and Python inherits its environment. A partial input line or foreground command returns BUSY. File transfers are workspace-only. Ending the app process releases the guest.

For on-device tests, configure a separate test bundle name, use a signing profile for that name, and install the `default` and `ohosTest` HAPs with test data. Removing a test module from an installation that holds real conversations can invalidate the application's HUKS keys and leave its encrypted database unreadable. Use only the signed `default` HAP for an in-place upgrade of a user's installation and verify that an existing conversation opens afterwards. See the [device test and release checklist](../../docs/dev/release.md).

The device suite exercises a Python exception, a binary SQLite round trip, cancellation of a job with a background process, and execution of a subsequent job. It also checks that an interactive shell preserves its working directory, receives terminal dimensions and interrupts a running command. Replace `TEST_BUNDLE` with the separate test bundle name and `DEVICE` with its HDC identifier.

```sh
hdc -t DEVICE shell aa test -b TEST_BUNDLE -m entry_test -s unittest OpenHarmonyTestRunner -s timeout 240000 -w 240
```
