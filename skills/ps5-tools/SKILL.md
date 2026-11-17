---
name: ps5-tools
description: Control a jailbroken PS5 over the LAN from Windows with these PowerShell scripts - FTP upload and download, recursive sync, log reading, payload loading, disc eject, reboot and shutdown. Use when the user asks to install a game on the PS5, copy files to or from it, check its logs, load a payload, or power-cycle or eject it.
---

# ps5-tools

PowerShell 5.1 scripts for a jailbroken PS5 on the LAN. They use raw sockets and built-in .NET only,
so there is nothing to install. Run them from the repository root.

## Setup

Every script reads the console address from `PS5_HOST`, or takes `-HostAddr`:

```powershell
setx PS5_HOST 192.168.x.y      # new shells only
.\find-ps5.ps1                 # scan the local /24 when the address is unknown
```

Do not hard-code an address in scripts, docs or commits.

## Scripts

| Script | Does | Example |
|---|---|---|
| `ps5-ftp.ps1` | One FTP op: `list upload get mkdir delete rmdir rename stat size` | `.\ps5-ftp.ps1 -Action upload -Remote /data/games/Game.iso -Local G:\Game.iso` |
| `ps5-sync.ps1` | Upload a directory tree, skipping files whose remote size matches; `-Force` re-uploads and `-VerifyOnly` only checks. Exit 1 on any problem | `.\ps5-sync.ps1 -LocalRoot C:\dump\app0 -RemoteRoot /data/_install/PPSA00000` |
| `ps5-logs.ps1` | Read a console log over FTP with `-Pattern`, `-Context`, `-Tail` or `-SaveTo`; `-List` shows known logs; `-Live` streams klogsrv | `.\ps5-logs.ps1 -Log shadowmount -Pattern 'Installing|REG' -Tail 20` |
| `ps5-ssm.ps1` | SystemStateManager command on :9112 (`STATUS REBOOT SHUTDOWN RESTMODE EJECT QUIT`) | `.\ps5-ssm.ps1 -Command EJECT` |
| `ps5-payload.ps1` | Send a payload `.elf` to elfldr on :9021 | `.\ps5-payload.ps1 -File .\payloads\SystemStateManager.elf` |
| `find-ps5.ps1` | Scan a /24 for ports 2121, 1337 and 21 | `.\find-ps5.ps1 -Subnet 10.0.0` |

`lib/Ps5Ftp.ps1` is the shared raw-socket FTP client. Transfers stream, so multi-GB files work.

## Related tools

These scripts move files and drive payloads. Three upstream projects cover what they don't; clone
them next to this repo:

| Need | Project | Notes |
|---|---|---|
| Watch, record or screenshot the console screen | [Glint](https://github.com/MiladRTX/Glint) | Payload serves H.264 + audio on :7231; `Glint.exe` or a browser views it. Upload its ELF with `ps5-ftp.ps1` to `/data/pldmgr/payloads/glint/` (name it `Name-version-ps5.elf`). 60 Hz only; tested on 12.60/13.60 |
| Let an agent see the screen and press buttons | [ps5-agent-remote](https://github.com/Jeff-Kazzee/ps5-agent-remote) | Sony Remote Play, no payload. MCP server (`ps5_look`, `ps5_press`, `ps5_power`, ...) on 127.0.0.1:8765 |
| Write your own payloads and home-screen apps | [ps5-homebrew-starter](https://github.com/MiladRTX/ps5-homebrew-starter) | Built in WSL/Linux. Deploy payloads with `ps5-payload.ps1`, apps with the folder-format flow below |

## Install a folder-format title

ShadowMount+ registers titles from directories under `/data/homebrew/<TITLEID>` that hold the app0
contents directly (`eboot.bin`, `sce_sys/`, ...). Stage the upload outside the scan root, then move it
in with one rename so the scanner never sees a half-written title:

```powershell
.\ps5-sync.ps1 -LocalRoot 'C:\dump\PPSA00000-app0' -RemoteRoot /data/_install/PPSA00000
.\ps5-ftp.ps1 -Action rename -Remote /data/_install/PPSA00000 -To /data/homebrew/PPSA00000
```

Both paths are on `/data`, so the rename is atomic. The next scan (every 15 s) installs the title and
logs `[REG] Installed NEW!` in `/data/shadowmount/debug.log`. Re-running `ps5-sync.ps1` resumes an
interrupted upload because matching sizes are skipped.

## Install an image-format title

ShadowMount+ mounts `.ffpkg` (UFS, recommended), `.exfat` and `.ffpfs` images. An image dropped into
`/data/homebrew` was not auto-discovered in the tested build, so list the full path in
`/data/shadowmount/manual.lst`:

```powershell
@(
  '/data/homebrew/PPSA00000.ffpkg'
  '/data/homebrew/PPSA11111.exfat'
) | Set-Content .\manual.lst -Encoding ASCII
.\ps5-ftp.ps1 -Action upload -Remote /data/shadowmount/manual.lst -Local .\manual.lst
```

The scanner mounts the image, registers the title through the normal install pipeline, then unmounts
it. `mount_img.lnk` in `/user/app/<TITLEID>` tells the launch hook where to remount from. Image titles
are read-only mounts by default (`mount_read_only=1`).

## Logs and recovery

- The ShadowMount scanner pauses while any title is running, so installs started during gameplay can
  look stuck.
- ShadowMount can crash while an app exits. `debug.log` stops at
  `[GAME] process exited, awaiting same-app handoff`, the mount and `/system_ex/app/<TITLEID>` link
  stay behind, and scan lines stop. Installed titles survive; discovery and installs do not.
- Recover with a payload restart, not a reboot:

  ```powershell
  .\ps5-payload.ps1 -File .\payloads\ShadowMountPlus.elf
  ```

  On startup the payload removes stale mounts and links, installs queued sources and logs
  `Found N games.`
- Watch the install path with
  `.\ps5-logs.ps1 -Log shadowmount -Pattern 'Installing|REG|IMG' -Tail 20`.
  `-Log shadowmount-prev` is the previous run, which is what to read after a crash.

## ftpsrv quirks

- Raw sockets are used because `FtpWebRequest` mis-parses subpaths on ftpsrv.
- `PASS` answers `502`; ftpsrv logs in on `USER`. This is normal.
- `MKD` on an existing directory is `550 File exists`, so directory checks go through `CWD`.
- `SIZE` on a missing path is `213 18446744073709551615`, not `550`; the client maps that sentinel to
  missing.
- `RNFR`/`RNTO` work on files and directories on the same filesystem, so staging plus rename is the
  safe install path.
- SELF files (`eboot.bin`, `.prx`) are decrypted on download and LIST/SIZE report the decrypted size.
  Uploads are byte-exact. Use `-DisableSelf` for the original bytes when verifying a hash.
- `ps5-ssm.ps1 -Command QUIT` stops the SystemStateManager server until its payload is relaunched.

## Dependencies

- Windows PowerShell 5.1 or later (PowerShell 7 on Windows also works).
- Built-in .NET classes for TCP, file and text I/O; no external packages or modules.
- The `NetTCPIP` module, which ships with Windows, for `find-ps5.ps1`.
- Console-side services: ftpsrv on :2121, elfldr on :9021, optionally klogsrv on :3232 and
  SystemStateManager on :9112.
- No administrator rights required.

## Safety

Uploading, deleting, ejecting, rebooting, shutting down or loading a payload changes the console.
State what you are about to run and confirm with the user first.

See [docs/ecosystem.md](../../docs/ecosystem.md) for the payload layout, ports and failure modes.
