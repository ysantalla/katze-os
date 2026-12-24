# Images, updates and signatures

Building and publishing, `bootc switch`, upgrades and rollback, the signature policy, and the update notification.

## Verified

Images build, publish and verify with `cosign.pub`, and pull without credentials.

**Verified in a VM (`base`):** Incus container with IPv4, DNS and internet; Incus VM boots with IPv4, and its agent can take over 60 s to come up (`incus exec` was confirmed later on a KDE guest); `incus-admin` group (the user is no longer put in it since 2026-11-26); Flatpaks; `bootc switch` from a local disk to GHCR; `bootc upgrade`; the update notification, end to end as reported by the owner; zsh, Starship, Konsole profile and Yakuake.

**Verified in a VM (`xps16-da16260`, `45.20261105`, 2026-11-05):** boots from a local disk; `bootc switch` to GHCR; no layered packages; `bootc rollback` in both directions, with the home directory kept; Flatpak install. `bootc switch --enforce-container-sigpolicy` deploys as `ostree-image-signed`, and `bootc upgrade --check` reports no error, but that was the same digest, so no new image has been accepted or refused under it yet.

**Verified in a VM (`xps16-da16260`, `45.20261106`, 2026-11-05):**
- Enforced signatures: an image signed with the current key was accepted through both `bootc switch` and `bootc upgrade`, and an image signed with the old key was refused with a signature error, leaving the deployments unchanged.

**Verified in a VM (`xps16-da16260`, `45.20261111`, 2026-11-11):** after `bootc upgrade`, it boots kernel 7.3.3-300.fc45 and reaches Plasma on Wayland, as shown by the owner's Info Center. Nothing else was checked on it.

**Verified in the same VM (2026-11-24), after the signing key was rotated:**
- A plain `bootc switch` to `ghcr.io/ysantalla/base:latest`, without `--enforce-container-sigpolicy`, was refused ("invalid signature") while the VM ran an image with the old key. With the new key downloaded to `/etc/pki/containers` and the policy pointed at it, the same switch fetched 200 layers (4.3 GB) and the VM booted `45.20261124` from the registry, with Koko, the teal schemes and the panel backgrounds in it. `mcelog.service` is the only failed unit.
- On that image, with the policy back on the key it ships: `bootc upgrade --check` reports no changes, and with the policy pointed at another key it is refused. So the signature is checked on every pull, whatever the origin says.
- The daily warning about unsigned updates (`image-signature.sh`) said the opposite and is removed.

**Verified in the VM (2026-11-24):** after the switch to the registry, `katze-update.timer` fetched a newer image by itself and the VM booted it on the next restart. Later that day an image downloaded with `bootc upgrade` was applied by `systemctl reboot`, and one downloaded after a restart waited for the next.

**On the XPS (2026-12-01), from a checkout, not from the image:** the update notice stayed open from 2026-11-27, so `45.20261130`, staged on 2026-11-30, was never announced: `katze-update-notify.service` was still starting. With the new `update-notify.sh` and copies of the units under other names, watching a scratch file: the notice ends by itself after its lifetime (tried with 6 s), a newer version closes the open notice and shows its own, and so does starting the announce service by hand, as the daily timer does. Each notice left was closed on the session bus, and stopping the service ends with `Result=success`.

**On the XPS (2026-12-08), on the published image `45.20261204`:** `katze-update.timer` staged `45.20261207` and `45.20261208` by itself, and `katze-update-announce.timer` showed the notice at 10:00 on each day an update waited. The owner had seen none of them: Do Not Disturb was on, so no notice came on screen, and the script closed each one after its four hours, which also took it out of the history. With Do Not Disturb on, the notice of `45.20261208` was in the history with its **Restart now** button while its service ran (the owner's screenshot).

**On the XPS the same day, from a checkout, with copies of the new `update-notify.sh` as transient user units (6 s on screen, a button that writes a file):** Plasma sends `NotificationClosed` with reason 1 after the notice leaves the screen (9 s and 66 s after it was sent, in different runs) and keeps the entry: closing it by hand afterwards still gave a reason 3. The script now ignores reason 1, and its service was still active after it. Stopping the service closes the notice and ends with `Result=success`, with no `gdbus monitor` left. A copy that was waiting when `plasma-plasmashell.service` restarted went on waiting for a notice that was gone, and Plasma numbers notices from 1 again, so the script now forgets its notice when the notification server leaves the bus and shows it again when it is back: seen with a test copy, whose ID went from 2 to 1.

**Failed units on the XPS (2026-12-08), image `45.20261204`, none of them ours:**
- `grub-boot-success.service` (user): `grub2-set-bootflag` cannot write under `/boot`, which is read-only. The image now masks its timer for every user; not built or booted yet.
- `systemd-remount-fs.service`: `/etc/fstab`, written by Anaconda on this machine, has a line for `/` (btrfs, `ro`), and `/` is the composefs overlay, which refuses the remount ("No changes allowed in reconfigure"). The image cannot change that file. The owner commented the line out on 2026-12-08 (a copy is in `/etc/fstab.bak`): after `systemctl daemon-reload` and a restart of the unit it is `active`, and `systemctl --failed` lists no system unit. Not rebooted since. `findmnt --verify` also reports `/home` listed before `/var`, as it was before: `/home` is a link to `/var/home`, systemd orders the two mounts itself, and that line was left alone.
- `ibus-portal.service` (user): "Not connected to the ibus bus". Something asked for it over D-Bus on 2026-12-07 and IBus does not run in this Plasma session. Left alone.

**An image that did not start (2026-12-14), on the XPS:** `45.20261213` stopped at a black screen with a pointer, twice; `45.20261212`, picked in the boot menu, works. The journal of both failed starts has `plasma-login-greeter: symbol lookup error: /lib64/libKF6KIOWidgets.so.6: undefined symbol: KFormat::formatByteSize(double, int, ...)` and `plasma-login.service` exiting with 127, while KWin ran. That image has 26 `kf6-*` packages at 6.33.0 and 55 at 6.32.0. The build log shows why: `kinoite-main:45` was the build of 2026-12-11 in three of our runs (digest `7ce7b75a`), and `dnf5 install` of `packages.txt` upgraded 117 packages, since KDE Gear 26.12 in Fedora's `updates` needs Qt 6.12. The build of 2026-12-12 upgraded none. The update timer staged the same image again two hours after the rollback entry was picked.

**The checks that would have stopped it, the same day, on the XPS:** the new `programs_resolve` and `one_version` of `tests/smoke.sh` pass on the running `45.20261212`, and inside the root of the `45.20261213` deployment (bubblewrap) report 27 programs and two Frameworks versions. The same `ldd -r` over Qt's plugins gives four false alarms on the good image (Discover's backends), so plugins are left out.

**The lock (`lock.sh`), the same day, in a container of a local `base:45` of two weeks before (Qt 6.11.2, Frameworks 6.32.0):** without it, `dnf5 install kolourpaint` would upgrade 124 packages, Qt among them. With it: `kolourpaint` 26.08.3 from `updates-archive` and no upgrade, and `kf6-kdav` and `kf6-kplotting`, which that image does not have, at 6.32.0 instead of 6.33.0. `lock.sh off` leaves upstream's empty list. The first pull request build with only the shipped packages locked installed the older applications, upgraded nothing, and failed the new check because `kf6-threadweaver` came at 6.33.0: that is what the hold on whole sets is for.

**Going back from an image without a login screen (2026-12-14), in a copy of the test VM (QEMU, `base` `45.20261209`, autologin and the first-run wizard off), with two images from a registry on the host:** `45.test-a`, the local `base:45` plus `boot-check.sh`, its unit and the new `update-allowed.sh`, and `45.test-b`, the same with `plasma-login-greeter` not executable. After `bootc switch` to the first, `katze-boot-check.service` wrote its digest to `/var/lib/katze/boot/good` 15 to 20 s into the boot. After `bootc upgrade` to the second and a restart: "did not show its login screen in 90 seconds" at 94.6 s, `bootc rollback`, a restart, and the VM was on `45.test-a` again 100 s after the broken image started, with the greeter running, the second digest in `bad` and its version in `undone`. `update-allowed.sh` then exited 1: "is still the image that did not start here". With the first-run wizard on, its session counted as someone logged in; the check now asks for a uid of 1000 or more, which was not booted.

**Starting an image in a VM (`tests/boot-test.sh`), 2026-12-14.** On the XPS, on a copy of the test VM (UEFI, `45.20261209`): "PASS the login screen is up, 24 s after the kernel started", 29 s in all; with a drop-in that makes `plasma-login.service` run `/bin/false`: "no login screen", FAIL, and the journal lines of that unit. In CI, on pull request #113's build: `bootc install to-disk` of the rechunked `base` on the Ubuntu runner, started with BIOS and KVM, PASS 27 s after the kernel started. The whole step, with the copy into root's storage and the install, took 7 min 16 s of a 17 min 50 s job.

**Updates on demand (2026-12-16), written on the XPS, not built or run from an image yet.** `katze-update.timer` now only runs `bootc upgrade --check`, and `katze-update-download.service` downloads when the notice's Download button asks. What was checked while writing it:
- `tests/smoke.sh`'s `update_state_follows`, run against the checkout with `bootc`, `skopeo` and `rpm-ostree` replaced: the states for nothing new, a newer digest, a download that runs, fails and is reset by the next check, a staged image, and a digest in `bad`; and the download giving up after its attempts.
- On the XPS, image `45.20261214` (bootc 1.17.1, polkit 127), `pkcheck --action-id org.freedesktop.login1.reboot` from a transient user service answers yes, so polkit takes a user service for the active local session, which `50-katze-update.rules` asks for. The rule itself was not loaded.
- bootc's binary has the strings `Update available for:`, `Added layers:` and `cachedUpdate`, which `update-check.sh` and `update-state.sh` read. `sudo bootc upgrade --check` was not run, so the exact lines are from bootc's source as remembered.

**The update check on the XPS (`45.20261220`, read on 2026-12-24):** `katze-update.timer` ran every six hours and `bootc upgrade --check` found each new image, with the lines `update-check.sh` reads (`Added layers:     75    Size: 2.0 GB`). `/run/katze` had `available`, the version, the size and two changes from the image's label. But `katze-update.service` ended with status 2 each time: without `/etc/katze/update.conf`, `sed` fails and `pipefail` ends the script, after the state is written. Fixed, with a test in `tests/smoke.sh` (`update_check_runs`) that passes with the fix and fails with the script of before, both run on the XPS with the commands replaced; not run from an image yet.

**What an update downloads, from the manifests on GHCR (2026-12-24):** 2.0 GB from `45.20261220` to `45.20261224`, and between two builds in a row 800 MB (2026-12-22) to 1.8 GB. Two layers are new in every build: the XPS's own (398 MB) and `base`'s last one (316 MB, the initramfs and what no package owns).

**Why so many layers were new (2026-12-24):** every build log says "Found existing image at target but it's not chunked, will create new image", and no published layer has the `ostree.components` annotation that `--previous-build` reads: `podman push` drops it. So each build made its own layout.

**The new rechunk (`.github/scripts/rechunk.sh`), the same day, on the XPS with two images made from a local `base:45` of 2026-11-26:** the OCI directory has the annotation in every layer. The second image, which only changed one small file, against the first: 2 of 201 layers are new, the commit (9.5 MB) and the one with the initramfs and what no package owns (310 MB). A 30 MB file marked with `user.component` kept its layer. Loaded into podman, the second image passes `bootc container lint`. Not tried there: two images with different packages.

## Not tested yet

- The XPS's image rechunked: `bootc upgrade` to it from an image that was not, and what an update downloads from the second build on. The first one downloads nearly everything, since the layout is new.

- Updates on demand, all of it on a machine: what `bootc upgrade --check` prints and leaves in `bootc status` (`cachedUpdate`) on a real update, the size in the notice, the change list from the image's label (CI has not built one with it), the Download, Cancel and Try again buttons through polkit, a download cut in the middle going on from its layers, `mode=auto`, and the notice's text.

- A build that fails in the VM step for a real reason: only the script's own FAIL was seen, locally.
- The `upstream-age` job of `build.yml`: it only runs on `main`. Its age calculation gave 3 days by hand on 2026-12-14.
- `bootc switch` to the dated tag of the running image, which `README.md` gives as the way to stop following a broken `latest`.
- After an image is undone by `katze-boot-check.service`: the notice at login (`boot-undone.sh`), that it goes away when a later image starts, and the download starting again once the registry has another digest. Only the first two have a stub test in `tests/smoke.sh`.
- `katze-boot-check.service` on the XPS, where the disk prompt and the TPM come before the login screen, and a start that never reaches `graphical.target`, which it cannot see.

- The update notice's **Restart now** button, from the new script: neither on screen nor from the history after the notice expired, where Plasma may not offer it any more. Nobody pressed it in the tests of 2026-12-08.
- The new update notice with Do Not Disturb off, and from a published image.
- The new script right after Plasma's shell restarts, with a real four hours: a test copy with 6 s showed its notice again, as it should, and Plasma closed that one for good (reason 3) eight seconds later.
- What ends the new script when the whole notification history is cleared: a test copy ended then, and its log has no signal for its own notice.

- The change list in the update notification (`update-changes.sh`): it needs two published images that both carry `/usr/share/katze/changelog`.
- `pins.yml` and `prune.yml` on GitHub: opening the issue, and deleting versions, which may need the package to give this repository the Admin role.
- A pull request of documentation only: that the skipped `base / build` satisfies the required check.

- What `--enforce-container-sigpolicy` adds on top of that, and the two-step key rotation in `README.md`.
- Installing stock Kinoite and running `bootc switch`, the path `README.md` recommends. All VM results started from a bootc-image-builder disk.
- **Restart now** in the update notification. It now calls Plasma's `org.kde.Shutdown` `logoutAndReboot` and falls back to `systemctl reboot`; neither the call nor the prompt for unsaved work was tried in a session.
- A published build after the action updates of 2026-11-06 (`podman-login` 2, `push-to-registry` 3, `buildah-build` 3, `cosign-installer` 4 with cosign 2.5.2): check that an enforcing machine accepts it and that layers are still reused.
- The metered check and the old image warning on a real session. Their scripts were only exercised in a container, with stubs.

## Known small improvements, not applied

- A wrong ID in `flatpaks.list` makes `katze-flatpaks.service` retry every hour without end.
- `mise run build` reuses a stale local base.
