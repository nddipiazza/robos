---
title: "Pass Manager Vault"
package: pass-manager
category: security-vault
landing: /pass-manager/
icon: pass-manager.svg
summary: "KeePassXC (.kdbx) password vault with YubiKey touch unlock, Quick Import All from other databases, and sync through your RobOS Server."
description: "Create, open, unlock and edit KeePassXC .kdbx keystores, unlock them with a YubiKey FIDO2 touch or a master password, import every entry from another .kdbx in one click, and keep a vault in step across devices with the RobOS Pass Sync server."
related:
  - /big-wins/
permalink: /pass-manager/reference/
---

Pass Manager keeps your passwords in a standard KeePassXC `.kdbx` file (by default `~/.config/robos/vault/robos-passwords.kdbx`). Every action runs `keepassxc-cli`, so the same file opens in KeePassXC on any computer or phone. The engine is `packages/robos-lib/kdbx-vault.js`.

## Requirements

- `keepassxc-cli` on the PATH (Ubuntu: `apt install keepassxc-minimal` or `keepassxc`).
- Optional: a FIDO2 security key (YubiKey or Yubico Security Key) for touch unlock.
- Optional: a RobOS Server running the Pass Sync service, for sync between devices.

## Use it

1. On first start, **Create KeePassXC Keystore** asks for a path and a master password. You can also bind a physical key: touch it to unlock, require the key and the password together, or use the key alone.
2. When the keystore is locked, touch your key or enter the master password. **Lock** in the header locks it again.
3. The left panel shows groups and entries; the search box filters them. Select an entry to copy its username or password, **Edit** it, or **Delete** it. **+** adds an entry and can generate a password.
4. **Open…** switches to another `.kdbx`, **New…** creates one, and **⚙** shows the database settings and binds a security key.

## Import all entries from another database

**Import…** merges every group and entry of another `.kdbx` into the open keystore.

![Import panel listing a recent database that is already unlocked]({{ '/assets/pass-manager/import-all-candidates.png' | relative_url }})

- **Recent databases** lists other `.kdbx` files you have opened. One that is already unlocked shows **Unlocked · 1-click**: click **Import All** and you are done.
- For any other file, click **Browse…**, then enter its master password, choose its key file, or tick **It uses the same master password**.
- **Preview Changes** lists what would be added or updated without changing anything. **Import All** applies it.

![Preview of the entries an import would add]({{ '/assets/pass-manager/import-all-preview.png' | relative_url }})

Entries are matched by their KeePass UUID. When both files contain the same entry, the newer edit wins. Nothing is removed from your keystore, the other file is not changed, and importing the same file twice changes nothing.

## Sync through your RobOS Server

The RobOS Pass Sync service stores your encrypted `.kdbx` file on your RobOS Server, with a revision history. The server never sees your passwords.

On the server:

```bash
bash packages/pass-manager/bin/install-pass-sync-server.sh
```

```bash
robos-pass-sync-server --print-token
```

In Pass Manager, click **Sync**, enter the server address (for example `192.168.1.25:19237`) and the token, and click **Save & Test Connection**.

![Sync panel after merging changes from two devices]({{ '/assets/pass-manager/server-sync-merged.png' | relative_url }})

- **Publish to Server** uploads the open keystore as a new server vault. On your other devices, click **Link** next to it.
- **Sync Now** uploads your changes, downloads changes from other devices, or, when both changed, merges the two and uploads the result. Tick **Sync automatically** to sync after every change and whenever you unlock.
- Under **Vaults on the server** you can **Rename** a vault, open its **History**, **Save As…** any revision to a separate `.kdbx` file, or delete it from the server. Local files are always kept.
- In **History**, **Restore** rolls your keystore back to an older revision. Your other devices get the restored copy on their next sync, and your previous local file is kept next to it.

![Revision history of a server vault]({{ '/assets/pass-manager/server-sync-history.png' | relative_url }})

The full REST API, server settings and HTTPS setup are in the [Pass Manager architecture notes](https://github.com/nddipiazza/robos/blob/main/docs/pass-manager.md).

## Notes

- Only one Pass Manager window runs at a time; a second launch focuses the first.
- Unlocked keys are kept only in `/dev/shm` and are wiped when you lock or unplug your security key.
- Merging needs the keystore to be unlocked. If someone changed the master password on another device, Pass Manager asks for the server copy's password.
