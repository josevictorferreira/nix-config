# Post-Quantum Encryption Plan — nix-config

**Date:** 2026-12-03
**Status:** planned
**Trigger:** NSA, "NSA Advises Immediate Transition to Post-Quantum Cryptography" (press release, 2026-12-02) and the advisory "Immediate Actions to Push Toward Post-Quantum" (CSA PP-26-4956, Dec 2026).
**Companion plan:** `~/Workspace/homelab/post-quantum-encryption-plan.md` (cluster, ingress, certificates, node SSH).

## Why

The advisory says attackers are already collecting encrypted data to decrypt later ("harvest now, decrypt later"). New AI-assisted cryptanalysis results add to the quantum threat. It asks for this, in order:

1. Inventory where cryptography is used.
2. Move TLS to version 1.3 with post-quantum key exchange.
3. Move roots of trust and certificate authorities.
4. Reissue certificates and signatures.
5. Update software to get post-quantum support, then make it use only post-quantum options.
6. Isolate what can't be upgraded.

The target suite is CNSA 2.0: ML-KEM-1024, ML-DSA-87, LMS/XMSS for firmware, AES-256 and SHA-384. The interim suite is CNSA 1.0: P-384 and RSA-3072 or larger. The advisory lists EdDSA and curves other than P-384/P-521 as not approved.

For a personal setup, the order that matters is:

1. **Confidentiality first.** Fix anything whose ciphertext an attacker can record today.
2. **Authentication next.** Signatures and logins only matter once a quantum computer exists, so they come second.

## Inventory (verified 2026-12-03)

| Item | Where | Current | Status |
|---|---|---|---|
| SOPS secrets | `.sops.yaml`, `secrets/secrets.enc.yaml` | 2 classical X25519 age recipients (`josevictor`, `josevictorferreira`) | **Needs change.** The repo is **public**, so the ciphertext is already harvested. |
| SSH key exchange (client) | OpenSSH 10.6p2 | `mlkem768x25519-sha256` negotiated with GitHub | OK |
| SSH key exchange (zeh-pc sshd) | `services.openssh` in `modules/system/security.nix` | `mlkem768x25519-sha256` first | OK |
| SSH host keys (zeh-pc) | NixOS default `services.openssh.hostKeys` | `rsa` (4096), `ed25519`, `mldsa44-ed25519` | **Drop RSA** |
| User SSH key | `~/.ssh/id_ed25519`; `authorizedKeys` in `modules/hosts/zeh-pc/default.nix:130` and `modules/hosts/zeh-mac/default.nix:85` | Ed25519 | Authentication only; low priority |
| `~/.ssh/config` github.com | user file | `StrictHostKeyChecking no`, `UserKnownHostsFile=/dev/null` | Not a PQC issue, but it accepts any host key. Worth fixing while touching SSH. |
| Git commit signing | git config | Not configured | Nothing to migrate |
| Git transport | `git@github.com:` remotes | PQ hybrid key exchange | OK |
| Symmetric encryption (chacha20-poly1305, AES-GCM) | everywhere | 256-bit keys | OK. Grover's algorithm at most halves symmetric strength, and 256-bit keys keep a wide margin. |

## Phase 1 — SOPS to post-quantum age recipients (highest priority)

Tools available:

- `age` v1.3.2 generates hybrid ML-KEM-768 + X25519 keys with `age-keygen -pq`. Their public keys start with `age1pq1…`.
- `sops` 3.13.3 can encrypt to and decrypt with these keys. It also accepts a file with both classical and PQ recipients (tested 2026-12-03). Plain `age` refuses that mix, but sops encrypts the data key separately for each recipient. That allows a staged migration.

Steps:

1. On **zeh-pc**: `age-keygen -pq -o ~/.config/sops/age/pq-keys.txt`.
   Back the key up offline, the same way as the current key.
2. On **zeh-mac**, do the same.
3. Find out which file `jvf.system.security.sopsAgeKeyPath` points to (`modules/system/security.nix:50`). sops-nix reads keys from that one file. Append each new PQ secret key to it, so the file holds both the old and new keys during the transition.
4. Add both `age1pq1…` public keys to `.sops.yaml` next to the classical ones. Run `sops updatekeys secrets/secrets.enc.yaml`.
5. **Verify sops-nix** (rev `d5abe5e`) can decrypt with the PQ key:
   - `make rebuild` on zeh-pc.
   - Confirm every `/run/secrets/*` entry exists and is non-empty.
   - Then temporarily remove the classical key from the key file and run `sudo systemctl restart sops-nix` (or re-run activation). Secrets must still decrypt.
   - If sops-nix's bundled age is too old for PQ keys, bump the `sops-nix` input first.
6. Remove the classical recipients from `.sops.yaml`. Run `sops updatekeys` again. Remove the classical key from the key file.
7. **Rotate the secret values** in `secrets/secrets.enc.yaml` (API tokens, passwords). Re-encrypting does not protect old commits: the old ciphertext stays in public git history, encrypted to classical keys only.

**Gate:**
- `grep -c 'age1pq1' .sops.yaml` returns 2.
- No classical `age1…` recipients remain.
- `make rebuild` succeeds.
- Secrets decrypt on zeh-pc and zeh-mac.

## Phase 2 — SSH host keys and SSH hygiene

1. In `modules/system/security.nix`, inside the `services.openssh` block, set the host key list explicitly without RSA:

   ```nix
   services.openssh = lib.mkIf cfg.enableSsh {
     enable = true;
     hostKeys = [
       { type = "mldsa44-ed25519"; path = "/etc/ssh/ssh_host_mldsa44_ed25519_key"; }
       { type = "ed25519"; path = "/etc/ssh/ssh_host_ed25519_key"; }
     ];
   };
   ```

2. Run `make rebuild`. Then delete the leftover `/etc/ssh/ssh_host_rsa_key*` files by hand; NixOS only stops loading them and doesn't remove them.
3. Check zeh-mac's sshd. Remote Login uses macOS's own sshd config, which nix-darwin doesn't manage here. Look at `sshd -T | grep -i hostkey` and decide separately.
4. Replace the github.com block in `~/.ssh/config`:
   - Drop `StrictHostKeyChecking no` and `UserKnownHostsFile=/dev/null`.
   - Pin GitHub's published host keys in `known_hosts` instead.

**Gate:**
- `sudo sshd -T | grep -i hostkey` lists no RSA key.
- `ssh -v localhost true 2>&1 | grep 'kex: algorithm'` shows `mlkem768x25519-sha256`.

## Phase 3 — User keys (low priority, authentication only)

1. Generate `ssh-keygen -t mldsa44-ed25519 -f ~/.ssh/id_mldsa44_ed25519` on zeh-pc and zeh-mac. OpenSSH already lists it in the default `IdentityFile` order.
2. Add the public keys to the `authorizedKeys` lists:
   - zeh-pc: `modules/hosts/zeh-pc/default.nix:130`
   - zeh-mac: `modules/hosts/zeh-mac/default.nix:85`
   - homelab: see the companion plan.
3. Keep Ed25519 for GitHub until GitHub accepts ML-DSA keys. That support is unverified, so check GitHub's docs before switching.
4. Once every host accepts the new key, remove the Ed25519 entries from the host-to-host `authorizedKeys`.

## Watch list (no action possible yet)

| Item | Waiting on |
|---|---|
| Browser TLS (Brave/Firefox) | Already negotiate X25519MLKEM768 with servers that support it. Nothing to configure. |
| GitHub SSH user keys | GitHub support for `ssh-mldsa44-ed25519` keys |
| Tailscale (WireGuard, Curve25519) | Tailscale adding post-quantum support. A WireGuard preshared key would add protection, but Tailscale doesn't expose that option. |
| Firmware / Secure Boot | Vendor support for ML-DSA or LMS signatures. Not under our control. |

## Out of scope here

AI tooling lives in the `zeh-ai-tooling` input and has no crypto config of its own. Cluster TLS, the cert-manager certificate, Flux and node SSH are covered in the homelab plan.
