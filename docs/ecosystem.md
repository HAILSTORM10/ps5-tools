# Ecosystem notes

How the jailbreak stack that these tools talk to fits together, and the failure modes worth
knowing before changing anything. Paths and ports are the defaults shipped by the payloads; the
observations marked *observed* come from hands-on testing rather than upstream docs.

## Payloads and ports

| Payload | Port | Notes |
|---|---|---|
| ftpsrv | 2121 | FTP server. Logs in on `USER`; `PASS` answers `502`. See the quirks in the README. |
| elfldr | 9021 | Raw ELF over TCP, then half-close. `ps5-payload.ps1` implements it. |
| klogsrv | 3232 | Kernel log stream; serves one client. `ps5-logs.ps1 -Live`. |
| SystemStateManager | 9112 | `STATUS REBOOT SHUTDOWN RESTMODE EJECT QUIT`. Not autoloaded. |
| ShadowMountPlus | 10101 | Local HTTP API, bound to `127.0.0.1` — only reachable on the console. |
| Orbit Store service | 34177 | Started by `orbit_store.elf`. |
| Glint | 7231 | Screen/audio stream and browser dashboard, while the payload runs. One viewer at a time. |

Startup payloads are listed one per line in `/data/pldmgr/autoload.txt` and run when the payload
manager starts. On some setups that happens after the jailbreak entry point rather than at boot,
so a reboot needs that manual step again — restarting a payload is preferable to rebooting.

## Storage map

| Path | Holds |
|---|---|
| `/data/homebrew/<TITLEID>/` | folder-format app0 contents (`eboot.bin`, `sce_sys/`, ...) |
| `/data/homebrew/*.ffpkg`, `*.exfat` | image-format titles |
| `/data/shadowmount/config.ini` | runtime overrides; the shipped file is a fully commented template |
| `/data/shadowmount/manual.lst` | extra sources, one path per line, re-read by the scanner |
| `/data/shadowmount/manual.status` | install state for manual sources (payload-managed) |
| `/data/shadowmount/debug.log` | payload log; `.1` is the previous run |
| `/data/shadowmount/image_index.bin` | image metadata cache (payload-managed) |
| `/data/pldmgr/payloads/<name>/` | downloaded ELFs plus `.json` metadata (source, version, SHA-256) |
| `/user/app/<TITLEID>/` | `mount.lnk` / `mount_img.lnk`, `icon0.png`, `sce_sys` |
| `/user/appmeta/<TITLEID>/` | `param.json` and icon/pic assets the home screen uses |
| `/mnt/shadowmnt/<name>_<hash>` | live image mount point |
| `/data/orbit-store/` | Orbit's own launcher ELF copy, `state.json`, `startup-status.json` |
| `/data/ps5-react/PPSA99058/` | Overdrive's data (download list, settings) |

## How a title reaches the library

1. ShadowMountPlus finds a source in a scan path or in `manual.lst`: a folder containing
   `sce_sys/param.json`, or an image (`.ffpkg` UFS, `.exfat`, `.ffpfs`).
2. Images are mounted under `/mnt/shadowmnt`, nullfs-linked to `/system_ex/app/<TITLEID>`, and the
   title is registered through the SceShellCore TitleDir bridge (`AppInstallAll` consumed,
   `result=0x00000000`).
3. The image is then unmounted; `mount_img.lnk` in `/user/app/<TITLEID>` tells the launch hook
   where to remount it from. Folder titles use `mount.lnk` instead.
4. A new title logs `[ACTION] Installing: <name> (<TITLEID>)`, then `[REG] Installed NEW!`, and
   raises a `NOTIFY: installed game ...` toast.

Installed folder and image titles survive payload restarts; only discovery and installation stop
while the payload is down.

## ShadowMountPlus 1.7-beta5fix1 *observed*

- **The scanner pauses while any title is running.** New folders, `manual.lst` edits and images
  are not processed until the app exits, so an install during gameplay can look stuck for as long
  as the game is open.
- **It can crash while handling an app exit.** Signature: `debug.log` stops at
  `[GAME] process exited, awaiting same-app handoff`, no `finalizing`/unmount lines follow, the
  `/mnt/shadowmnt/<...>` mount and `/system_ex/app/<TITLEID>` link remain, and the 15-second scan
  lines stop.
- **Recovery is a payload restart, not a reboot:**

  ```powershell
  .\ps5-payload.ps1 -File <ShadowMountPlus_1.7-beta5fix1.elf>
  ```

  On startup it removes stale mount links, cleans the old mount directory, remounts and installs
  anything queued, then reports `Found N games.` The ELF and its checksum live in
  `/data/pldmgr/payloads/ShadowMountPlus/`, or download from
  <https://github.com/drakmor/ShadowMountPlus/releases>.
- **Images in `/data/homebrew` were not auto-discovered** even though folder titles there are.
  Listing the image path in `manual.lst` installed it. Treat `manual.lst` as the reliable route for
  standalone images on this version.

## Store apps

| App | Title ID | Payload / image | Notes |
|---|---|---|---|
| Orbit Store | PPSA99177 | `PPSA99177.ffpkg` + `orbit_store.elf` | TV app in **Games**; the ELF is the service and browser UI, in **Media**, TCP 34177. GPLv3. |
| Overdrive | PPSA99058 | `Overdrive-PPSA99058.exfat` | TV app only. Keeps its data in `/data/ps5-react/PPSA99058`. |

Both are image titles and follow the `manual.lst` flow. Their launchers can start the matching ELF
through elfldr on 9021, so no separate loader is needed once elfldr is running. Orbit's Library
needs ShadowMount's loopback API on the same console; it never starts or configures ShadowMount
itself.

Removing a store app means deleting the image **and** deleting the title from the home screen.
Dropping only the file leaves a registered title whose launch hook has nothing to mount; the next
payload restart removes the stale `mount.lnk`, but the library entry stays until it is deleted on
the console.
