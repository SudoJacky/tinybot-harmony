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

The second engine is for x86-64 emulators. The scripts stage the libraries under `entry/libs/<ABI>/` and the kernel and `root-v8-apps.qcow2` under `entry/src/main/resources/rawfile/linux/`. The engine and guest both use a dedicated virtio serial port for terminal traffic. Rebuild the guest image after editing its scripts. For networking, rebuild the engine and the guest image together. When upgrading from the UART transport, rebuild both engine ABIs and the guest image before packaging. Build the entry HAP with the project's normal DevEco SDK and local signing configuration. A clean checkout builds the existing QuickJS tool without those assets. The engine build cache defaults to `~/tinybot-tci-build` and can be moved with `TCI_BUILD_DIR`.

The engine script pins the [HiSH QEMU fork](https://github.com/harmoninux/qemu/tree/50ce7096eb6b338bee88a0960c543f93f1b16959) and checks that TCI and statically linked libslirp are enabled. The guest script verifies the [HiSH kernel release](https://github.com/harmoninux/linux-config/releases/tag/kernel-20260228) and installs signed packages from Alpine v3.22. Patch versions can change within that repository. For redistribution, retain the matching sources, build configuration and license notices for the kernel, emulator and packages.

The v8 guest ships with Flask, requests, Beautiful Soup, feedparser, openpyxl, Pillow, pypdf, PyYAML and pip. Set `TINYBOT_LINUX_PROFILE=minimal` to build a smaller image with the standard library and SQLite. The build checks imports with the target interpreter and sizes the filesystem from the installed files. Run `tinybot-info` in the guest to see installed versions, commands and the availability of project and mount directories. Missing optional packages are reported as `null`.

For project-specific dependencies, enable the project directory and networking, then run `python3 -m pip install --only-binary=:all: --disable-pip-version-check --no-cache-dir --target "$TINYBOT_PROJECT_DIR/packages" "package==version"` with a trusted, pinned wheel. Set `PYTHONPATH="$TINYBOT_PROJECT_DIR/packages"` only for commands that need it. The guest never installs into its read-only system or loads a workspace package implicitly. Only successful workspace tasks save the project snapshot.

## Run and verify

Run `python scripts/linux-runtime/test-guest-apps.py` on any development host for the guest environment and arguments contract.

On the Linux build host, run `python3 scripts/linux-runtime/test-guest-console.py` to check terminal editing state and bounded pipe capture. Run `node scripts/test-linux-console.cjs` to check fragmented serial frames, terminal search, copying and quoting. Use `node scripts/test-linux-runtime.cjs` for runtime lifecycle and file exchange, and `node scripts/test-linux-workbench.cjs` for editor ownership, guarded saves, live receipts and handoff.

In a chat with code calculation enabled, ask Tinybot to use `run_linux` to query a SQLite database from its private workspace. To run the example below, set `language` to `shell`, `inputPath` to `items.db`, and `outputPath` to `summary.csv`.

```sh
sqlite3 -header -csv input 'select sum(n) as total from items' > output
```

The tool also accepts Python source. It reports the program's exit code and separate stdout and stderr, capped at 16 KiB each. In the shared shell, the terminal shows output as it arrives. Excess output is drained without filling the guest filesystem. A nonzero exit reaches the agent as a failed tool result. The singular `inputPath` and `outputPath` use `/work/input` and `/work/output`. For a batch, use `inputPaths` or `outputPaths` instead of the corresponding singular field. For example, `inputPaths: ["raw/a.csv", "raw/b.csv"]` and `outputPaths: ["report.csv", "stats/count.txt"]` expose the inputs at `/work/inputs/raw/` and create output directories under `/work/outputs/`. Write both requested files there. Only declared regular files are collected. File names are relative to the private workspace, with up to 24 paths and 128 MiB in each direction, subject to available storage. The host streams binary data, refuses overwrites and rolls back staged outputs if publication fails. Rebuild the v8 image and remove earlier generated guest images from the packaging directory before running the new host. The guest has a read-only root and defaults to offline mode. The shared shell starts as root in its own user and mount namespaces. Workspace-mode jobs run as an unprivileged user. Each tool call has its own receipt.

In Settings → Tools and permissions → Sandbox management, choose a 30, 60, 120 or 300 second execution timeout. Up to 16 workspace tasks can wait for the shared job channel. Waiting does not consume the execution timeout. Cancelling a queued task removes just that task. Explicit terminal commands are never deferred to a different shell state. Guest RAM can be set to 192, 256 or 384 MiB or an integer from 192 MiB to half of the device's physical RAM. Run a warm-up manually or opt in to warm-up when the app opens. **Run self-test** checks the unprivileged working directory and queries an in-memory SQLite database with Python, without loading user files. The displayed time excludes guest startup. Startup has a separate duration in task history. Warm-up starts the app’s single Linux guest and its interactive shell in the background. With startup warm-up enabled, the guest also loads the shared-shell command handler before it reports ready. On-demand use starts the same guest on first access and loads the handler with the first shell tool call. Phones embed it in the app process, while tablets and 2-in-1 devices use one managed native child. Memory changes take effect after relaunch. Disabling Linux pauses the guest.

**Allow sandbox network access** in Sandbox management enables outbound IPv4 through QEMU user-mode NAT. The terminal and `run_linux` share that access, including host-reachable LAN endpoints. A guest started offline needs an app restart to attach the network adapter. In a guest started with networking enabled, the switch disconnects or reconnects the adapter in place. Test DNS and HTTPS from the terminal with `curl --fail --max-time 15 https://example.com/`. Use the switch to disconnect it and repeat the same request to verify that it fails.

Enable the persistent directory for the active project to save regular files and directories in `/work/project` after successful jobs. Use the system folder picker to attach local folders to the active project or conversation. Each workspace-mode task receives fresh read-only snapshots under `/work/mounts/<name>`. Directory data is streamed through sparse disks, so available device storage determines capacity. The workspace import and export permissions also apply to these features.

## Workbench

On a phone, open **Browser and Linux** from the chat menu and choose **Linux terminal**. A chat receipt opens in a bottom sheet. On tablets and 2-in-1 devices, open the Linux tab alongside the chat and files. Use Ctrl+backtick to toggle the panel. Inside the terminal, Ctrl+F searches the scrollback, Ctrl+Insert or Ctrl+Shift+C copies text and Ctrl+C interrupts the foreground command. The touch key row can follow the keyboard or stay visible or hidden.

- **Script** runs Python or BusyBox sh in the isolated workspace. Insert the SQLite example for a quick calculation, or the CSV example to produce a new `report.csv` and open it from the receipt. Ctrl+Enter runs, and Ctrl+S saves the source file. A new path is create-only. Opening an existing private `.py` or `.sh` file from its file menu supplies the version needed for an update. Unsaved drafts belong to the conversation and workspace, and live only in memory.
- **Files** in the editor accepts one relative path per line. The file menu can also add a private workspace file to the input list. Mapping an existing name as output fails to protect the original. When editing a prior single-file task, the original guest paths are preserved.
- **Tasks** shows recent assistant receipts from the conversation and local manual runs. Up to 16 completed manual runs stay in memory for the app session, plus active jobs. Open a run to stop it, inspect output, follow a published file or edit its script. Running an edited command always uses workspace isolation.
- Use the edit button on a complete Python or shell code block in a chat answer to review the code before running it. Quoting the terminal, a script or a task prepares a chat draft for review. No message is sent automatically.

Open the Linux Console from the browser launcher or the **Open terminal** button in Sandbox management. Copy uses the selection when present and otherwise copies the visible terminal screen. Scroll up to read history and tap the down arrow to return to live output. It connects to the app’s persistent sandbox root shell. Navigating away, disconnecting the view, or backgrounding the app preserves the working directory, environment and running commands while the app process lives. Typing `exit` starts a new shell in the same guest. By default, each tool call runs unprivileged in a fresh working directory and PID namespace in the same guest. It cannot change the live shell’s directory or variables. For explicit `session: "terminal"` requests, the app asks for one-time confirmation even in automatic mode. Shell source then runs in the live shell and Python inherits its environment. A partial input line or foreground command returns BUSY. File transfers are workspace-only. Ending the app process releases the guest. The guest supervisor imports trusted worker modules once, on the first job or during opted-in prewarming. Each user program still executes in a fresh process.

For on-device tests, configure a separate test bundle name, use a signing profile for that name, and install the `default` and `ohosTest` HAPs with test data. Removing a test module from an installation that holds real conversations can invalidate the application's HUKS keys and leave its encrypted database unreadable. Use only the signed `default` HAP for an in-place upgrade of a user's installation and verify that an existing conversation opens afterwards. See the [device test and release checklist](../../docs/dev/release.md).

The device suite exercises a Python exception, a binary SQLite round trip, a multi-file transfer with a 5 MiB binary file and an empty file, cancellation of a job with a background process, and execution of a subsequent job. It verifies publication rollback on a name conflict and restoration of a project's last successful snapshot. It also checks that an interactive shell preserves its working directory, receives terminal dimensions and interrupts a running command. Replace `TEST_BUNDLE` with the separate test bundle name and `DEVICE` with its HDC identifier.

```sh
hdc -t DEVICE shell aa test -b TEST_BUNDLE -m entry_test -s unittest OpenHarmonyTestRunner -s timeout 240000 -w 240
```
