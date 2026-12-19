#pragma once
#include <dlfcn.h>
#include <algorithm>
#include <cstdint>
#include <stdexcept>
#include <string>
#include <unistd.h>
#include <vector>

#ifndef TINYBOT_LINUX_TB_MIB
#define TINYBOT_LINUX_TB_MIB 32
#endif
inline constexpr int LINUX_TB_MIB = TINYBOT_LINUX_TB_MIB;
static_assert(LINUX_TB_MIB == 32 || LINUX_TB_MIB == 64 || LINUX_TB_MIB == 128);
#ifdef TINYBOT_LINUX_CORTEX_A72
inline constexpr char LINUX_CPU[] = "cortex-a72";
#else
inline constexpr char LINUX_CPU[] = "max,sve=off";
#endif

using LinuxEngineEntry = int (*)(int, char **);

inline LinuxEngineEntry LoadLinuxEngine()
{
    void *library = dlopen("libqemu-system-aarch64-tci.so", RTLD_NOW | RTLD_LOCAL);
    if (!library) throw std::runtime_error(dlerror());
    auto entry = reinterpret_cast<LinuxEngineEntry>(dlsym(library, "qemu_system_entry"));
    if (!entry) throw std::runtime_error(dlerror());
    return entry;
}

inline int LinuxMemoryLimitMiB()
{
    const auto pages = sysconf(_SC_PHYS_PAGES);
    const auto pageSize = sysconf(_SC_PAGESIZE);
    if (pages <= 0 || pageSize <= 0) return 0;
    // Leave at least half of physical RAM for HarmonyOS and the host process.
    const auto halfMiB = static_cast<uint64_t>(pages) * static_cast<uint64_t>(pageSize) / (2 * 1024 * 1024);
    return static_cast<int>(std::min<uint64_t>(halfMiB, INT32_MAX));
}

inline bool LinuxMemorySupported(int memoryMiB)
{
    return memoryMiB >= 192 && memoryMiB <= LinuxMemoryLimitMiB();
}

inline int RunLinuxEngine(LinuxEngineEntry entry, const std::string &dir, int memoryMiB)
{
    const auto assets = dir.substr(0, dir.rfind('/')) + "/tinybot-linux-assets-v12-inputs";
    std::vector<std::string> options = {
        "tinybot-linux", "-no-user-config", "-nodefaults",
        "-machine", "virt,gic-version=2", "-accel", "tcg,thread=single,tb-size=" + std::to_string(LINUX_TB_MIB),
        "-cpu", LINUX_CPU, "-m", std::to_string(memoryMiB), "-smp", "1", "-display", "none",
        "-chardev", "socket,id=terminal,path=" + dir + "/tty,server=on,wait=off",
        "-device", "virtio-serial-pci,id=ttybus,addr=7",
        "-device", "virtserialport,bus=ttybus.0,nr=1,chardev=terminal,name=tinybot.terminal", "-monitor", "none",
        "-kernel", assets + "/kernel", "-append",
        "root=/dev/vda ro rootwait console=tty0 init=/linux-init panic=1",
        "-drive", "if=none,id=root,format=qcow2,readonly=on,file=" + assets + "/root-v12-inputs.qcow2",
        "-device", "virtio-blk-pci,drive=root,addr=4",
        "-drive", "if=none,id=job,format=raw,file=" + dir + "/exchange",
        "-device", "virtio-blk-pci,drive=job,addr=5",
        "-drive", "if=none,id=workspace,format=raw,discard=unmap,file=" + dir + "/workspace",
        "-device", "virtio-blk-pci,drive=workspace,addr=6",
        "-drive", "if=none,id=shell,format=raw,discard=unmap,file=" + dir + "/terminal",
        "-device", "virtio-blk-pci,drive=shell,addr=9",
        // Direct kernel boot has no PCI option ROMs. Start paused so an offline
        // guest cannot send any traffic before the host disconnects the link.
        "-netdev", "user,id=tinybot-net,ipv6=off",
        "-device", "virtio-net-pci,netdev=tinybot-net,addr=8,romfile=",
        // Only an explicit loopback host forward can reach this interface.
        // Slirp's restricted backend refuses guest-initiated connections.
        "-netdev", "user,id=tinybot-local,net=192.0.2.0/24,ipv6=off,restrict=on",
        "-device", "virtio-net-pci,netdev=tinybot-local,addr=a,romfile=",
        "-S", "-no-reboot", "-no-shutdown", "-qmp", "unix:" + dir + "/qmp,server=on,wait=off"
    };
    std::vector<char *> argv;
    for (auto &option : options) argv.push_back(option.data());
    argv.push_back(nullptr);
    return entry(static_cast<int>(options.size()), argv.data());
}
