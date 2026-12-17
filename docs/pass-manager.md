# RobOS Pass Manager — KeePassXC (`.kdbx`) Single-Archive Vault & YubiKey FIDO2 Unlock

**RobOS Pass Manager** (`packages/pass-manager`, debug port `:19113`) replaces traditional directory-based GPG `pass` stores with a single-archive **KeePassXC `.kdbx` 4.1** password studio backed by `packages/robos-lib/kdbx-vault.js` and unlocked by a physical **YubiKey / FIDO2 Security Key** via the CTAP2.1 `hmac-secret` extension.

![RobOS Pass Manager 1-Touch YubiKey Unlock](assets/images/pass-manager/01-unlock-yubikey.png)

## Architecture

![KeePassXC .kdbx and YubiKey FIDO2 hmac-secret Architecture](assets/images/pass-manager/kdbx-yubikey-architecture.png)

```mermaid
flowchart LR
  subgraph YK["Physical Security Key (/dev/hidraw0 • 1050:0402)"]
    TOUCH["Capacitive Gold Touch Disc<br/>User Presence (UP=1)"]
    ECDH["CTAP2.1 ClientPin ECDH<br/>PinProtocolV2 Shared Secret"]
    HMAC["FIDO2 hmac-secret Extension<br/>32-Byte Salt -> 256-Bit Hardware Secret"]
    TOUCH --> ECDH --> HMAC
  end

  subgraph ENGINE["RobOS Keystore Engine (packages/robos-lib/kdbx-vault.js)"]
    WRAP["AES-256-GCM Key Envelope<br/>robos-passwords.kdbx.fido2.json<br/>(1-Touch / Touch-Only / 2FA PBKDF2)"]
    SHM["Volatile RAM Session Cache<br/>/dev/shm/robos-kdbx-session-UID.json (0600)<br/>Wiped on Lock, Auto-Lock or USB Unplug"]
    CLI["keepassxc-cli Bridge<br/>db-create / ls / show / add / edit / rm / db-info"]
    HMAC --> WRAP --> SHM --> CLI
  end

  subgraph CONSUMERS["Single-File Archive & RobOS Apps"]
    KDBX[("robos-passwords.kdbx<br/>KDBX 4.1 • AES-256 • Argon2id")]
    PM["RobOS Pass Manager (:19113)<br/>Entry Tree, Editor & Generator"]
    HK["RobOS Hardware Keys (:19218)<br/>Keystore Guard & Unplug Auto-Lock"]
    PU["RobOS Pass Unlock (:19122)<br/>Daily Desktop Unlock Prompt"]
    CLI --> KDBX
    SHM --> PM
    SHM --> HK
    SHM --> PU
  end
```

## Key Capabilities

1. **Single-Archive KDBX 4.1 Container (`robos-passwords.kdbx`)**: Encrypts the entire hierarchy—group names, titles, usernames, passwords, URLs, UUIDs, and notes—inside one portable `.kdbx` file (`AES-256`, `Argon2id`).
2. **Physical YubiKey Unlock via FIDO2 `hmac-secret`**: Works with FIDO-only keys (such as the **Yubico Security Key C NFC**, Firmware 5.7.1, USB ID `1050:0402`) as well as YubiKey 5 Series keys by negotiating an ECDH shared secret (`PinProtocolV2`) and evaluating a deterministic 32-byte hardware HMAC-SHA256 secret on physical touch (`UP=1`).
3. **Three Protection Modes**:
   - **1-Touch Physical Key OR Master Password** (unlock with a single YubiKey touch; keep Master Password as backup)
   - **Physical YubiKey Touch ONLY** (zero master password)
   - **2FA Composite Key** (`PBKDF2-HMAC-SHA256` combining Master Password + Physical YubiKey Touch)
4. **Volatile `/dev/shm` Session & Auto-Lock**: Active unlocked session keys live only in `/dev/shm/robos-kdbx-session-<uid>.json` (`0600`; on macOS and Windows see [macOS and Windows](#macos-and-windows)), shared by the RobOS apps that use the vault. A session ends:
   - when you click **Lock**, or the computer restarts
   - after **30 minutes without use** or **12 hours after unlocking**, whichever comes first. Any RobOS app that next reads the session ends it (`kdbx-vault.getUnlockedSecret`), and an open Pass Manager window checks every 15 seconds. Reading the vault counts as use. A status check (`getVaultStatus`) does not, so an app that only shows whether the vault is locked never keeps it open. Sessions written before auto-lock existed count from their unlock time.
   - when the screen locks or the computer goes to sleep, while Pass Manager is open. It follows `org.gnome.ScreenSaver` / `org.freedesktop.ScreenSaver` `ActiveChanged`, logind `Session.Lock` and `PrepareForSleep` through `gdbus monitor`.
   - when the YubiKey is unplugged, while RobOS Hardware Keys is running with *Lock session on unplug* on.

   An ended session keeps only `lockedReason` / `lockedAt`, never the key, and the unlock screen says why it is asking again. The limits are set in **Database Settings → Auto-lock** and saved as `autoLock` in `~/.config/robos/vault/vault-settings.json` (`idleMinutes`, `maxHours`, `onScreenLock`, `onSuspend`; `0` turns a time limit off). They apply to every database and every RobOS app. On lock, Pass Manager also clears a password it copied to the clipboard.

## macOS and Windows

Pass Manager and its engine run on Linux, macOS and Windows. The platform pieces live in `packages/robos-lib/kdbx-platform.js`:

- **`keepassxc-cli`**: found on the PATH, then where the KeePassXC installers put it (`/Applications/KeePassXC.app/Contents/MacOS/keepassxc-cli`, Homebrew, `%ProgramFiles%\KeePassXC\keepassxc-cli.exe`). Apps started from the Dock or Start menu don't get the shell's PATH, which is why the fixed locations matter. `ROBOS_KEEPASSXC_CLI` overrides it. When it is missing, unlock says how to install KeePassXC instead of "wrong password".
- **Python with `python-fido2`**: `python3` (plus Homebrew and system paths on macOS), or `py -3` / `python` on Windows, preferring one that can `import fido2`. `ROBOS_PYTHON` overrides it.
- **Session file**: Linux keeps it in `/dev/shm`. Elsewhere it goes in the per-user temp folder, and each session records the computer's boot time (`bootedAt`), so a session from before a restart is dropped.
- **YubiKey on Windows**: since Windows 10 1903 only elevated programs can open a FIDO key over raw HID. When raw HID finds no key on Windows, the enroll and unlock scripts switch to `WindowsClient` (Windows' WebAuthn API) and ask for the raw `hmacGetSecret` output with the same credential and salt. That is the same value the CTAP path gets (not the hashed WebAuthn PRF value), so a key enrolled on Linux unlocks the database on Windows and the other way round. Windows shows its own touch and PIN prompt.
- **Screen lock and sleep**: Electron's `powerMonitor` (`lock-screen`, `suspend`) covers macOS and Windows; `gdbus monitor` is used only on Linux.

## Quick Import All From Another `.kdbx`

**Import…** (header, shown while the keystore is unlocked) merges every group and entry of another KeePass 2.x / KeePassXC database into the active keystore with `keepassxc-cli merge`, via `kdbxVault.mergeDatabase()` in `packages/robos-lib/kdbx-vault.js`.

![Import All preview](assets/images/pass-manager/import-all-preview.png)

- **Recent databases** lists other `.kdbx` files you opened in Pass Manager or that sit in the vault folder. A database that is already unlocked in this session shows **Unlocked · 1-click** and imports with a single click, without asking for its password again.
- For any other file, browse to it, then give its master password, an optional key file, or tick **It uses the same master password**.
- **Preview Changes** runs `merge --dry-run` and lists every group and entry that would be added, updated, moved or deleted. **Import All** applies the merge.
- Entries are matched by KeePass UUID. New entries are added and the newer edit wins when both files hold the same entry. Importing twice changes nothing, and the source file is never modified.

## RobOS Server Sync (`robos-pass-sync-server`, `:19237`)

Pass Manager can keep a keystore in step across devices through a CRUD service on your RobOS Server. The server stores only the encrypted `.kdbx` bytes and a revision history. Merging happens on the desktop, where the vault is unlocked.

![RobOS Server sync after a merge](assets/images/pass-manager/server-sync-merged.png)

![Server vault revision history](assets/images/pass-manager/server-sync-history.png)

```mermaid
sequenceDiagram
  participant A as Pass Manager (laptop)
  participant S as RobOS Pass Sync Server :19237
  participant B as Pass Manager (desk)
  A->>S: POST /api/vaults (publish, rev 1)
  B->>S: GET /api/vaults/:id/content (link → download)
  B->>S: PUT /content If-Match "1" (rev 2)
  A->>S: PUT /content If-Match "1"
  S-->>A: 409 Conflict (now rev 2)
  A->>S: GET /content (rev 2)
  A->>A: keepassxc-cli merge rev 2 into local
  A->>S: PUT /content If-Match "2" (rev 3)
  B->>S: GET /content (fast-forward to rev 3)
```

### Install the server

On the RobOS Server:

```bash
bash packages/pass-manager/bin/install-pass-sync-server.sh
```

```bash
robos-pass-sync-server --print-token
```

The installer copies `packages/pass-manager/server/` to `~/.local/share/robos/pass-sync-server`, creates the pairing token in `~/.config/robos/pass-sync-server/server-token` (mode `0600`), and enables the `robos-pass-sync-server.service` systemd user unit. By default it listens on `0.0.0.0:19237` so LAN devices can reach it. Set `ROBOS_PASS_SYNC_HOST=127.0.0.1` to keep it local behind RobOS App Mesh or a tunnel. Set `ROBOS_PASS_SYNC_TLS_CERT` and `ROBOS_PASS_SYNC_TLS_KEY` to serve HTTPS. `ROBOS_PASS_SYNC_MAX_REVISIONS` sets how many revisions are kept per vault (default 25).

### REST API

Every `/api/vaults` and `/api/google` request needs `Authorization: Bearer <token>`. After ten wrong tokens in a minute, that address gets `429` for the rest of the minute.

| Method | Path | Purpose |
|--------|------|---------|
| `GET` | `/api/health` | Liveness, no auth |
| `GET` | `/api/vaults` | List vaults |
| `POST` | `/api/vaults?name=&description=` | Create a vault; the body is the `.kdbx` bytes (revision 1) |
| `GET` | `/api/vaults/:id` | Vault record with revision history |
| `PATCH` | `/api/vaults/:id` | Rename or describe (JSON body) |
| `DELETE` | `/api/vaults/:id` | Delete the vault and its history (optional `If-Match`) |
| `GET` | `/api/vaults/:id/content` | Download the latest `.kdbx` (`ETag`, `X-RobOS-Revision`, `X-RobOS-Sha256`) |
| `PUT` | `/api/vaults/:id/content` | Upload the next revision; requires `If-Match: "<revision>"`. Returns `409` with the current record when another device uploaded first, and `428` when `If-Match` is missing |
| `GET` | `/api/vaults/:id/revisions` | Revision history, newest first |
| `GET` | `/api/vaults/:id/revisions/:rev/content` | Download a retained older revision |
| `GET` | `/api/google/accounts` | Google accounts signed in on the server (Cloud Accounts), with `driveAccess` |
| `POST` | `/api/vaults/from-google-drive` | Create a vault from a `.kdbx` already in Drive (`{ accountId, file, name? }`) and keep mirroring it |
| `GET` / `PUT` / `DELETE` | `/api/vaults/:id/google-drive` | Read, turn on or change (`{ accountId, folder?, fileName?, file? }`), or stop the Drive mirror. Stopping keeps the Drive file |
| `POST` | `/api/vaults/:id/google-drive/sync` | Check Drive now |
| `GET` | `/api/vaults/:id/incoming/:src/content` | Download a copy edited in Drive that waits for a desktop merge |
| `DELETE` | `/api/vaults/:id/incoming/:src` | Discard that copy; the server copy is written back to Drive |

`PUT /content` also accepts `X-RobOS-Resolves: google-drive:<sha256>`. It names the incoming copy that the upload has merged, and the server drops that copy only while its hash still matches.

Uploads that do not start with the KeePass 2.x signature are rejected with `415`. Uploading bytes identical to the current revision does not create a new revision.

### Use it in Pass Manager

1. Click **Sync** and enter the server address (for example `192.168.1.25:19237`) and the token, then click **Save & Test Connection**. The token is kept in `~/.config/robos/vault/sync-settings.json` (mode `0600`) and is never shown again in the UI.
2. **Publish to Server** uploads the active keystore as a new server vault. On another device, click **Link** on that vault. If no local file exists the server copy is downloaded; otherwise both are merged so nothing is lost.
3. **Sync Now** compares the local file and the server revision with the last sync:
   - only the local file changed → upload
   - only the server changed → download
   - both changed → download the server copy, merge it into the unlocked local vault with `keepassxc-cli merge`, and upload the result (retried if another device uploads in between)
4. **Sync automatically** syncs after every change and after unlocking.
5. **Vaults on the server** offers the rest of the CRUD operations: **Rename**, **History**, **Save As…** (download any revision as a standalone `.kdbx`) and delete. In **History**, **Restore** rolls the linked keystore back to an older revision. That revision is uploaded as the newest one, other devices pick it up on their next sync, and the previous local file is kept as `<name>.before-restore-<time>.kdbx`.

Merging needs the server copy's credentials. When the server copy has the same master password (the usual case), nothing extra is asked. If the master password was changed on another device, Pass Manager asks for the server copy's password. To trust a self-signed HTTPS certificate, add `"caFile": "/path/to/cert.pem"` to `sync-settings.json`.

### Google Drive mirror (phone KeePass apps)

The RobOS Server can keep each vault in step with one `.kdbx` file in Google Drive. Any KeePass app that opens files from Drive then uses the same vault: KeePassDX or KeePass2Android on Android, Strongbox on iOS, or KeePassXC on a computer with Drive for desktop. The Drive file is the same encrypted `.kdbx` and opens with the vault's master password.

![Turning on the Google Drive mirror for a server vault](assets/images/pass-manager/google-drive-setup.png)

**Setup.** On the RobOS Server, open RobOS Preferences → Cloud Suite Accounts and sign in with Google, with Google Drive access. The sync server reads that account from `~/.config/robos/cloud-accounts.json` and refreshes its token through `robos-lib` (found at `ROBOS_SHARED_LIB`, which the installer sets). Next, in Pass Manager's Sync panel, click **☁ Drive** next to a server vault and choose one of these:

- **Save to a file in Drive**. The default is `My Drive / RobOS Pass Sync / <vault>.kdbx`. You can paste a folder link and pick a file name. If a file with that name already exists there, it is used.
- **Use a .kdbx already in Drive**. Paste the file's share link, for example the file your phone already opens. If it differs from the server copy, a desktop merges the two (see below).

**＋ From Google Drive…** creates a new server vault from a `.kdbx` in Drive and keeps mirroring it. Other desktops can then click **Link** on it.

**How changes flow.** The server checks each mirrored file every `ROBOS_PASS_SYNC_DRIVE_POLL_SECONDS` seconds (default 60) and right after each upload. It compares Drive's `md5Checksum` (or `modifiedTime`) with the last version it saw:

| Drive file | Server since the last mirror | The server |
|---|---|---|
| unchanged | new revision | writes the revision to the Drive file |
| changed (phone edit) | unchanged | stores the Drive file as the next revision (`updatedBy: Google Drive (<email>)`); desktops fast-forward to it |
| changed | new revision too | keeps the Drive file as an **incoming** copy and stops writing to Drive |
| deleted or trashed | — | creates the file again from the latest revision |

The server never has the master password, so it never merges. When a vault has an incoming copy, the next **Sync Now** (or **⟳ Merge Now**) on a linked desktop downloads that copy and merges it into the unlocked keystore with `keepassxc-cli merge`. The desktop uploads the result with `X-RobOS-Resolves`, and the server writes the merged vault back to Drive. If an even newer phone edit arrives during the merge, its hash no longer matches, so it is kept for the next round instead of being dropped. A newer Drive edit replaces an older incoming copy, because the phone's file already contains its earlier changes. Before every write to Drive, the server checks Drive again, so a phone edit is never overwritten before it is merged.

![A phone edit and a laptop edit waiting to be merged](assets/images/pass-manager/google-drive-incoming.png)

![After the merge, the server sends the merged vault back to Drive](assets/images/pass-manager/google-drive-merged.png)

The Drive section shows the account, the file path, the synced revision, the last check and any error. It also has **↗ Open in Google Drive**, **⟳ Check Drive Now**, **Change…** and **Stop Mirroring**. **Discard** drops an incoming copy without merging it. To turn the mirror off for the whole server, set `ROBOS_PASS_SYNC_GOOGLE_DRIVE=0`.

Engine: `packages/robos-lib/kdbx-sync.js`. Server: `packages/pass-manager/server/` (`vault-store.cjs`, `sync-server.cjs`, `drive-mirror.cjs`). Tests: `packages/pass-manager/test/`.
