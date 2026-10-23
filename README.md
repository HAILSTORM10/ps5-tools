# ps5-tools

PowerShell 5.1 tools for a jailbroken PS5 on the LAN: FTP file access to ftpsrv, payload power/eject
control, and console discovery.

## Setup

Every script reads the console address from `PS5_HOST`, or takes `-HostAddr`:

```powershell
setx PS5_HOST 192.168.x.y      # new shells only
.\find-ps5.ps1                 # don't know the address? scans the local /24
```

## Scripts

| Script | Does | Example |
|---|---|---|
| `ps5-ftp.ps1` | One FTP op: `list upload get mkdir delete rmdir rename stat size` | `.\ps5-ftp.ps1 -Action upload -Remote /data/PCSX2/games/Game.iso -Local G:\Game.iso` |
| `ps5-sync.ps1` | Upload a directory tree (skips files whose remote size matches; `-Force` re-uploads), then check sizes. `-VerifyOnly` only checks. Exit 1 on any problem | `.\ps5-sync.ps1 -LocalRoot C:\src\PCSX2 -RemoteRoot /data/PCSX2` |
| `ps5-logs.ps1` | Read a console log over FTP with `-Pattern`/`-Context`/`-Tail`/`-SaveTo`; `-List` shows known logs; `-Live` streams klogsrv (:3232) | `.\ps5-logs.ps1 -Log kernel -Pattern 'cd0.*SCSI sense' -Tail 5` |
| `ps5-ssm.ps1` | SystemStateManager command on :9112 (`STATUS REBOOT SHUTDOWN RESTMODE EJECT QUIT`) | `.\ps5-ssm.ps1 -Command EJECT` |
| `ps5-payload.ps1` | Send a payload `.elf` to elfldr on :9021 (no reboot) | `.\ps5-payload.ps1 -File .\payloads\SystemStateManager.elf` |
| `find-ps5.ps1` | Scan a /24 for ports 2121/1337/21 | `.\find-ps5.ps1 -Subnet 10.0.0` |

`lib/Ps5Ftp.ps1` is the shared raw-socket FTP client. Transfers stream, so multi-GB files work.

## ftpsrv quirks

- **Raw sockets, not `FtpWebRequest`:** the .NET client mis-parses subpaths on ftpsrv.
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
