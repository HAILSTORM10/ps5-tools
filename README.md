# ps5-tools

PowerShell 5.1 tools for a jailbroken PS5 on the LAN: FTP file access to ftpsrv, payload power/eject
control, and console discovery.

Console layout, payload ports and the failure modes behind the install flows below:
[docs/ecosystem.md](docs/ecosystem.md).

## Setup

Every script reads the console address from `PS5_HOST`, or takes `-HostAddr`:

```powershell
setx PS5_HOST 192.168.x.y                    # LAN address, new shells only
setx PS5_HOST_FALLBACK raavivi-ps5.<tailnet>.ts.net   # tailscale name, optional (see below)
.\find-ps5.ps1                              # don't know the address? probes the fallback, then scans the local /24
```

### Remote access (tailscale)

`tailscale.elf` is in the console's autoload profiles, so after the jailbreak the
console joins the tailnet (`raavivi-ps5`, reachable wherever it is - travel, hotel
WiFi, a phone hotspot). With `PS5_HOST_FALLBACK` set to its MagicDNS name, every
script probes `PS5_HOST` first (zero overhead at home) and falls back to the
tailnet address when the console is not on the LAN. The name resolves through
public DNS, so this works even without MagicDNS enabled locally.

- The jailbreak itself is always done at the TV wherever the console is; after
  that, FTP, pldmgr, elfldr, klog and Glint (:7231 in a browser) all work remotely.
- `-HostAddr` still wins over everything and is never probed.
- An offline console fails the probes, so unreachable runs take a few extra
  seconds before the error.
- Hotel WiFi with a captive portal can block the tailnet: fall back to a phone
  hotspot (the phone is on the tailnet anyway).
- The console's tailscale node key expires - re-auth `tailscale.elf` on the
  console when it does (currently 2027-04-23).
- The crash-recovery pollers (`flash-autoload`, `watch-boot-stability`,
  `inject-after-settle`, `monitor-pkgmgr-install`) probe both addresses too, so a
  crash-looping console can be recovered remotely.

## Scripts

| Script | Does | Example |
|---|---|---|
| `ps5-ftp.ps1` | One FTP op: `list upload get mkdir delete rmdir rename stat size` | `.\ps5-ftp.ps1 -Action upload -Remote /data/PCSX2/games/Game.iso -Local G:\Game.iso` |
| `ps5-sync.ps1` | Upload a directory tree (skips files whose remote size matches; `-Force` re-uploads), then check sizes. `-VerifyOnly` only checks. Exit 1 on any problem | `.\ps5-sync.ps1 -LocalRoot C:\src\PCSX2 -RemoteRoot /data/PCSX2` |
| `ps5-logs.ps1` | Read a console log over FTP with `-Pattern`/`-Context`/`-Tail`/`-SaveTo`; `-List` shows known logs; `-Live` streams klogsrv (:3232) | `.\ps5-logs.ps1 -Log kernel -Pattern 'cd0.*SCSI sense' -Tail 5` |
| `ps5-ssm.ps1` | SystemStateManager command on :9112 (`STATUS REBOOT SHUTDOWN RESTMODE EJECT QUIT`) | `.\ps5-ssm.ps1 -Command EJECT` |
| `ps5-payload.ps1` | Send a payload `.elf` to elfldr on :9021 (no reboot) | `.\ps5-payload.ps1 -File .\payloads\SystemStateManager.elf` |
| `find-ps5.ps1` | Probe known hosts (`PS5_HOST_FALLBACK`, e.g. the tailscale name), then scan a /24 for ports 2121/1337/21 | `.\find-ps5.ps1 -Subnet 10.0.0` |
| `flash-autoload.ps1` | Flash pldmgr's `AUTOLOAD_LIST` in the brief pre-crash window of a boot that is crash-looping; `-List` defaults to the daily profile | `.\flash-autoload.ps1 -List 'kstuff.elf,...'` |
| `watch-boot-stability.ps1` | Verdict watcher for a payload-chain experiment: waits for the current session to power off, then STABLE/CRASHED on the next boot's crash window | `.\watch-boot-stability.ps1 -StableSeconds 150` |
| `inject-after-settle.ps1` | Wait for the chain to settle, load a payload by pldmgr name, then measure the crash window (the late-load experiment pattern) | `.\inject-after-settle.ps1 -Payload kstuff-1.15-12.60-dr-stable-mod-by-mrk.elf` |
| `monitor-pkgmgr-install.ps1` | PKG Manager (:8844) install progress to a verdict: completed / failed / stalled | `.\monitor-pkgmgr-install.ps1` |
| `watch-glint-death.ps1` | Tail `Glint.exe`'s log for stream starvation/reconnect lines, without touching the single viewer slot | `.\watch-glint-death.ps1` |

`lib/Ps5Ftp.ps1` is the shared raw-socket FTP client. Transfers stream, so multi-GB files work.

## Crash recovery (test-family kstuff)

If a kstuff test build crash-loops the console's payload deployment (~20-40 s after the jailbreak
window opens), do not hand-edit `autoload.txt` (pldmgr must rewrite it; `\r` or commas break it).
Run `flash-autoload.ps1` before the user's next power-cycle: it catches the pldmgr window and
POSTs `set_config` with a known-good list. The flashing cycle still crashes once (the old list is
already loading); the power-cycle after it boots the new list. Proven four times on 2026-11-28
recovering a 12.40 console from kstuff test-build crash-loops. During experiments, measure boots
with `watch-boot-stability.ps1` and late-load candidates with `inject-after-settle.ps1`.

## Related tools

These scripts move files and drive payloads. Three upstream projects cover what they don't; clone
them next to this repo:

| Need | Project | Notes |
|---|---|---|
| Watch, record or screenshot the console screen | [Glint](https://github.com/MiladRTX/Glint) | Payload serves H.264 + audio on :7231; `Glint.exe` or a browser views it. Upload its ELF with `ps5-ftp.ps1` to `/data/pldmgr/payloads/glint/` (name it `Name-version-ps5.elf`). 60 Hz only. **On our 12.40: works fresh after every jailbreak; 3 h stable at locked 1080p; a real stream death wedges the encoder until a console restart** (model in `.ecosystem\ps5\pc-tools.md`) |
| Let an agent see the screen and press buttons | [ps5-agent-remote](https://github.com/Jeff-Kazzee/ps5-agent-remote) | Sony Remote Play, no payload. MCP server (`ps5_look`, `ps5_press`, `ps5_power`, ...) on 127.0.0.1:8765 |
| Write your own payloads and home-screen apps | [ps5-homebrew-starter](https://github.com/MiladRTX/ps5-homebrew-starter) | Built in WSL/Linux. Deploy payloads with `ps5-payload.ps1`, apps with the folder-format flow below |

## Installing a folder-format PS5 game

ShadowMount+ registers titles from folders under `/data/homebrew/<TITLEID>` holding the app0
contents directly (`eboot.bin`, `sce_sys/`, ...). Stage the upload outside that scan root, then
move it in with one rename so the scanner never sees a half-written title:

```powershell
.\ps5-sync.ps1 -LocalRoot 'C:\dump\PPSA00000-app0' -RemoteRoot /data/_install/PPSA00000
.\ps5-ftp.ps1 -Action rename -Remote /data/_install/PPSA00000 -To /data/homebrew/PPSA00000
```

The rename is atomic because both paths are on `/data`; the next scan (every 15 s) installs and
registers the title — `[REG] Installed NEW!` in `/data/shadowmount/debug.log`. Re-running
`ps5-sync.ps1` resumes an interrupted upload, since files with matching sizes are skipped.

## Installing an image-format title

ShadowMount+ also mounts `.ffpkg` (UFS, recommended), `.exfat` and `.ffpfs` images. In the tested
build (1.7-beta5fix1) an image dropped into `/data/homebrew` was not auto-discovered, so list the
full path in `/data/shadowmount/manual.lst`, which the scanner re-reads:

```powershell
# manual.lst: one source path per line; empty lines and # comments ignored
@(
  '/data/homebrew/PPSA00000.ffpkg'
  '/data/homebrew/Other-PPSA11111.exfat'
) | Set-Content .\manual.lst -Encoding ASCII
.\ps5-ftp.ps1 -Action upload -Remote /data/shadowmount/manual.lst -Local .\manual.lst
```

It mounts the image, links it into `/system_ex/app/<TITLEID>`, installs it through the normal
pipeline, then unmounts it again — `mount_img.lnk` in `/user/app/<TITLEID>` tells the launch hook
where to remount from. Image titles are read-only mounts by default (`mount_read_only=1`).

## ShadowMount+ notes

- **The scanner pauses while any title is running.** New folders, `manual.lst` edits and images are
  deferred until the app exits, so an install started during gameplay looks stuck.
- **It can crash on app exit.** `debug.log` stops at `[GAME] process exited, awaiting same-app
  handoff`, the `/mnt/shadowmnt/...` mount and `/system_ex/app/<TITLEID>` link stay behind, and the
  15-second scan lines stop. Installed titles survive; discovery and installs do not.
- **Recover with a payload restart, not a reboot.** On startup it removes stale mounts/links,
  installs queued sources and logs `Found N games.`:

  ```powershell
  .\ps5-payload.ps1 -File .\payloads\ShadowMountPlus.elf
  ```

  The ELF lives on the console under `/data/pldmgr/payloads/ShadowMountPlus/`; `ps5-payload.ps1`
  can pull it with `ps5-ftp.ps1 -Action get` first if there is no local copy.
- **Watch the install path** with `.\ps5-logs.ps1 -Log shadowmount -Pattern 'Installing|REG|IMG' -Tail 20`;
  `-Log shadowmount-prev` has the previous run, which is what you want after a crash.

## ftpsrv quirks

- **Raw sockets, not `FtpWebRequest`:** the .NET client mis-parses subpaths on ftpsrv.
- **PASV data connections always dial the control-connection host:** ftpsrv advertises
  the IP of the interface it is bound to, which is unreachable when connected over
  tailscale, so the client ignores the advertised IP (curl `--ftp-skip-pasv-ip`
  semantics).
- **`PASS` gets `502`:** ftpsrv logs you in on `USER`. This is normal.
- **`MKD` on an existing directory is `550 File exists`**, and `SIZE` on a directory is a block
  count, so directory checks go through `CWD`.
- **`SIZE` on a missing path is `213 18446744073709551615`**, not `550`. The client maps that
  sentinel to "missing".
- **`RNFR`/`RNTO` work on files and directories** (same filesystem), so a tree can be uploaded
  to a staging directory and moved into place atomically.
- **SELF files are decrypted on download** (`eboot.bin`, `.prx`), and LIST/SIZE report the
  decrypted size. Uploads are byte-exact. Use `ps5-ftp.ps1 -Action get -DisableSelf` to get the
  original bytes for a hash check.
- **`-Live` can return 0 bytes**, probably because klogsrv serves one
  client and something else holds it. The PS5SX2 helper keeps its own copy in
  `/data/PCSX2/disc-tiles/kernel-log.txt` (`-Log kernel`), which is the dependable source for drive errors.
- **`ps5-ssm.ps1 -Command QUIT` kills the SystemStateManager server.** Relaunch the payload to get it back.
