# Shwe Mount

A very small menu bar app that opens NTFS (Windows) drives for **read and write** on Apple Silicon Macs.
It adds no kernel extension of its own. It finds the best NTFS driver already on your Mac and uses it.

| Order | Backend | Needs | Kext? | Password? |
|---|---|---|---|---|
| 1 | **FSKit `ntfs3g`** (xntfs) | xntfs from the Mac App Store, extension turned on | No | No |
| 2 | **ntfsmac** (anylinuxfs micro-VM over NFS) | `brew tap khr898/ntfsmac && brew install ntfsmac` | No | No |
| 3 | **ntfs-3g + macFUSE** | `brew install --cask macfuse` + `brew install gromgit/fuse/ntfs-3g-mac` | Yes (reduced security) | Yes |

If a backend fails, Shwe Mount tries the next one. If all of them fail, it gives the drive back to macOS as read-only.

## Install (one time)

```bash
# 1. a backend (recommended for M-series Macs, no kext):
brew tap khr898/ntfsmac && brew install ntfsmac && ntfsmac diagnose

# 2. build + install Shwe Mount
cd ShweMount && chmod +x build.sh shwemount && ./build.sh install
```

## Use

- **Menu bar → drive icon.** Each NTFS drive shows 🟢 Read/Write, 🟠 Read-only or ⚪️ Not mounted.
- **Auto-mount** is on by default. When you plug in a drive, it opens read/write in Finder.
- **Eject (safe to unplug)** flushes all writes first. Always use it before you unplug.
- **Backends…** shows what is installed and what to install.

## Terminal

```bash
shwemount list            # id  name  size  mountpoint  rw/ro/off  backend
shwemount mount disk4s1
shwemount eject disk4s1
shwemount auto            # all read-only NTFS → read/write
shwemount doctor
SHWE_BACKEND=ntfsmac shwemount mount disk4s1   # force one backend
```

## Notes

- **BitLocker:** run `ntfsmac mount diskXsY` once in Terminal. It asks for the key safely.
- **Windows "Fast Startup" / hibernated drives** mount read-only on every driver. In Windows, turn off Fast Startup, or use *Shut down* while holding Shift.
- State is kept in `~/.shwemount/state`. If `/Volumes` can't be used, mount points go in `~/ShweMount/`.
