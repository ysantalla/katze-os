# CLAUDE.md

Guidance for Claude Code (and any other contributor) working in this repository.
Read it fully before changing anything. `README.md` is the user-facing guide; this file explains how the project is built, the rules it follows, and how to make changes safely.

---

## 1. Project overview

`katze-os` produces personal, immutable operating system images for the owner's machines. Each image is an OCI container image that [bootc](https://bootc-dev.github.io/bootc/) deploys as a full OS: atomic updates, a read-only `/usr`, and one-command rollback.

- **Owner:** `ysantalla` (GitHub)
- **Registry:** `ghcr.io/ysantalla/<image>`
- **Desktop:** KDE Plasma (Fedora Kinoite family)
- **Build:** GitHub Actions, daily, signed with cosign
- **Goal:** a near-stock, robust system that never needs manual package layering on the machine. Everything that lives in `/usr` is defined here, in code.

### Images

| Image | FROM | Purpose |
|---|---|---|
| `base` | `ghcr.io/ublue-os/kinoite-main:${FEDORA_VERSION}` | Hardware-agnostic layer shared by every machine |
| `xps16-da16260` | `ghcr.io/ysantalla/base:${FEDORA_VERSION}` | Dell XPS 16 (2026), model DA16260 |

The layering is strict: **`base` contains nothing hardware-specific**, and machine images contain **only** what their hardware needs.

### What each layer provides

**From `kinoite-main` (upstream, not ours):** KDE Plasma, full ffmpeg codecs, Podman, Flathub, bootc. Since 2026-12-15 Universal Blue builds it on Fedora's Remix images (`quay.io/fedora-remix-atomic-desktops-preview`, its pull request #3187) instead of `fedora-ostree-desktops`: generic logos, and no Firefox, Fedora backgrounds or browser presets. The owner accepted that on 2026-12-16 ("me gustan sus cambios"), so Firefox is not added back: the browsers are Brave Origin and Chrome.

**`base` adds:**
- **Incus:** system containers and KVM virtual machines (`incus launch ... --vm`). The `incus` RPM does not pull in QEMU, so `packages.txt` adds it, and Incus VMs need `qemu-device-display-virtio-vga`. The `katze-incus` firewalld zone only gives instances DHCP and DNS, so they cannot reach the host's other ports, and the `katze-incus-out` policy lets them reach other networks. The `katze-incus-private` policy runs before it and rejects private addresses (RFC 1918, Tailscale's 100.64.0.0/10, link-local, IPv6 unique local), so an instance reaches the internet but not the local network or the tailnet. Tested in a VM on 2026-11-21 and 2026-11-24 with containers and IPv4 only: Incus VMs, IPv6 and a real tailnet are untested.
- **Brave Origin:** native RPM (`brave-origin`), the stripped-down Brave without Rewards, Wallet, VPN or AI features.
- **Google Chrome:** native RPM (`google-chrome-stable`), used for video calls. Same `/opt` handling as Brave (`chrome.sh`).
- **Browser defaults** (`browsers.sh`): `initial_preferences` asks for the system title bar and Qt colors on first run, in new profiles only. Both browsers chose Wayland without any flag in a VM (Chrome and Brave on `45.20261106`), so the image sets none.
- **Docker commands:** `podman-docker` makes `docker` run Podman, and `docker compose` runs the real Compose through the per-user `podman.socket`. `DOCKER_HOST` points graphical sessions at that socket (`environment.d`). `60-katze-compose.conf` silences the provider notice.
- **Katze theme:** two global themes, Katze Dark and Katze Light, in `system_files`. Each sets a color scheme (`KatzeDark`, `KatzeLight`), the `katze` Plasma style, a Katze Mono icon theme and a desktop layout: one panel, 56 px thick and always translucent, so it stays apart from a maximized window, with the virtual desktop switcher next to the tray and tray icons that scale with the panel. `plasma-theme.sh` also gives a new user two virtual desktops, one above the other, since Plasma hides the switcher with only one. `plasma-theme.sh` makes Katze Dark the default for new users and removes Fedora's global themes (their package stays, since `plasma-workspace` requires it), so only Breeze's and Katze's are offered. The Dark Mode switch in the panel, and switching at night, go between the two (`DefaultDarkLookAndFeel`, `DefaultLightLookAndFeel`). The layout only reaches a new user, or someone who applies the theme with its desktop layout. Applying a global theme clears a custom accent color.
- **Katze's color:** a blue, `#34AAE8` (52,170,232), in both color schemes. The owner chose it on 2026-11-25 over the teal `#00B09A`. The schemes hold what Plasma writes when that accent is applied to Breeze's colors with `TintFactor=0.05`, plus `[Colors:Header][Inactive]`, which Plasma leaves alone and takes `[Colors:Header]`'s accent. So the selection is a darker blue with white text in Katze Dark, and a light blue with black text in Katze Light. Plasma picks that text by contrast, and no scheme or style can force it: `#34AAE8` is the lightest shade of its hue that keeps white, and Breeze's own `#3DAEE9` gives black. A custom accent still works on top. The login screen (Plasma Login Manager) takes the color from the image's default scheme, unless settings were copied to it from System Settings.
- **`katze` Plasma style:** Breeze with the owner's taskbar indicators (the bar under a task 2.6 units high instead of 3, chosen on 2026-11-26 after 1.5 and 2.25 were too thin) and a panel that is 92% opaque instead of 85% (`plasma-theme.sh` makes its two files from the Breeze of each build, see the style's `README.md`), moved here from `ysantalla/plasma-tips` (it was `breeze-custom`). It has no `colors` file on purpose: with one, the panel and the launcher keep those colors whatever the scheme and accent are.
- **Windows and menus:** `plasma-theme.sh` sets the owner's Breeze choices in `/etc/xdg/breezerc`: no outline around windows, a medium shadow and menus 79% opaque. They reach a user without these keys in `~/.config/breezerc`.
- **Katze Mono icons:** `katze-mono.py` draws one icon per application, a white line glyph on a rounded shape in the application's color (`palette = "brand"`, chosen by the owner on 2026-11-26 out of some forty looks tried on the XPS): its brand's, or for KDE's applications its own icon's, or one chosen for it when that icon is dark or it had none (the owner found the grey shapes too dark on the panel, 2026-12-08; Konsole stays black, a dark grey in Katze Dark), from `[brand]` in `aliases.toml`. An application nobody listed, such as a Flatpak installed later, takes one of twelve colours by its icon's name (`others`), and the Trash, the document and run icons have colours of their own too, so Breeze's charcoal (`default`, a lighter grey in Katze Dark) is only left for an icon that is not an application and that nobody listed. So these shapes do not follow the accent; the tray's icons still do. Below 32 px an application keeps its shape, so the icon that bounces next to the pointer while it starts can be seen (the owner, 2026-12-08); the Trash and the other icons under `[small]` are the glyph alone there. `plasma-theme.sh` runs it at build time for the image's applications and for every alias, which covers Flatpaks that are not installed yet, into `/usr/share/icons/katze-mono` and `katze-mono-light`. `katze-icons.service` runs it at login for the user's own applications, into the same themes in the home directory. It also draws the run, folder, document and trash icons, which System Settings uses to preview an icon theme, so the Trash takes the shape too. Choices are in `usr/share/katze/katze-mono/aliases.toml`, and its `README.md` has the design rules and what was learned about Plasma: tray names, shortened names, colors. A panel that is already running keeps the icons it has drawn until `plasma-plasmashell.service` restarts. The owner's Tela icon theme is not included.
- **Interface fonts:** Inter 11 in `/etc/xdg/kdeglobals`, with no sub-pixel text in KDE or fontconfig, since OLED panels often lack RGB stripes (`plasma-theme.sh`). Noto stays the system sans-serif.
- **Koko:** native RPM, the image viewer KDE proposes as Gwenview's successor, chosen by the owner on 2026-11-24 over Gwenview. Fedora has 26.08, where it is called Photos; 26.12 arrives through the daily build. `build.sh` makes it the default for images in Fedora's `kde-mimeapps.list`, which names Gwenview: without that they opened in a browser.
- **Okular:** native RPM.
- **KCalc:** native RPM, 3 MiB. `kinoite-main` ships no calculator.
- **Haruna:** native RPM. It plays through `mpv-libs` and the full ffmpeg, both from negativo17 via `kinoite-main`. `yt-dlp` comes as a weak dependency.
- **Office fonts:** Carlito and Caladea, with the same metrics as Calibri and Cambria. Liberation already covers Arial, Times New Roman and Courier New. Microsoft's fonts stay out because this image is public; Fedora's `mscore-fonts` is an unrelated MuseScore package.
- **Terminal:** zsh with autosuggestions and syntax highlighting, Starship with a Powerlevel10k-style factory prompt, MesloLGS Nerd Font, Konsole and Yakuake defaults (`shell.sh`), a `Katze` color scheme for Konsole (Breeze's palette on the theme's background, with Katze's blue as the bright blue, 95% opaque with the background blurred: at 90% without blur, text behind the window got in the way of reading, 2026-11-26), `fastfetch` for a system summary, and `nvtop` for the GPU (load, clock, video engines, memory; no temperature or power on the XPS's integrated GPU), which the owner brought back on 2026-11-26 after removing it the day before. Personal settings go in `~/.zshrc`, and `~/.config/starship.toml` replaces the factory prompt. Its icons are Private Use characters that editors and copying can lose, so check them after editing (`grep -c $'\ue0b0'`).
- **Tailscale:** private network between the owner's devices (`tailscale.sh`). Login is done once on each machine with `sudo tailscale up`.
- **Firewall:** the default zone `katze-laptop` only lets in DHCPv6, mDNS, KDE Connect and GNOME Network Displays. Trusted networks go to `FedoraWorkstation` by hand, and the tailnet is accepted.
- **System Flatpaks** from a declarative list (Zed, Slack, ONLYOFFICE, GNOME Network Displays).
- **Flatpak launchers:** Slack and ONLYOFFICE get the owner's launch arguments through `katze-desktop-entries.service` and Flatpak overrides through `katze-flatpak-overrides.conf`.
- **Zed window borders:** `ZED_WINDOW_DECORATIONS=server` in `katze-flatpak-overrides.conf` makes KWin draw them. Zed keeps its own bar below, and the variable overrides Zed's `window_decorations` setting. Seen working with that setting on the owner's machine, not yet through the override.
- **`zed` command:** `/usr/bin/zed` runs the Flatpak's launcher, since Flatpak only exports it as `dev.zed.Zed`, outside `PATH`. It says so when Zed is not installed yet. The Flatpak keeps Zed out of paths outside the home directory, such as `/etc`.
- **First-boot and every-boot setup:** the `incus-admin` group, with nobody in it, and subuid/subgid ranges. That group is root without a password, so Incus is used with `sudo`; `setup.sh` took out, once, the wheel users that images before 2026-11-25 added (marker `/var/lib/katze/incus-admin-cleared`). A restricted project per user is planned (`docs/secrets-and-devbox.md`, section 8.2).
- **Our own update timer** (wall-clock, every 6 h and 10 minutes after a start, `Persistent=true`), which replaces any upstream updater and **downloads nothing**: `update-check.sh` runs `bootc upgrade --check`, a few kB, on any power and connection. The owner asked for this on 2026-12-16, for connections that drop or charge by the GB; before, the timer downloaded each daily image by itself. `update-state.sh` writes what is known to `/run/katze` (`update-state`: `available`, `downloading`, `failed`, `ready` or `none`), and `update-notify.sh` shows one notice per state with one button: **Download** (with the size bootc gives and a warning on battery or a metered connection), **Cancel**, **Try again**, **Restart now**. Download starts `katze-update-download.service` (`update-download.sh`: `bootc upgrade`, five attempts a minute apart), which `50-katze-update.rules` lets the user at the screen start and stop without a password. A downloaded image stays `ready` when the registry moves on: one download per restart. `mode=auto` in `/etc/katze/update.conf` starts the download by itself, on AC and a connection that is not metered only (`update-allowed.sh`). The notices list up to five of the changes the new image brings: CI writes the last commits that touch `images/` to `/usr/share/katze/changelog` and to the label `io.github.ysantalla.katze.changelog`, which is read from the registry before anything is downloaded, and `update-changes.sh` shows the ones the running image does not have. Nothing here reboots by itself. A notice leaves the screen after four hours and stays in Plasma's notification history with a working button, where Do Not Disturb also puts it, and `katze-update-announce.service` shows it again, closing one that is still open, when the state changes; `katze-update-remind.service` does so every day at 10:00 while a downloaded update waits. Only a stub test so far (`tests/smoke.sh`): see `docs/status/image-and-updates.md`. A daily user timer warns if the running image is over 14 days old.
- **Going back from an image that shows no login screen:** `katze-boot-check.service` (`boot-check.sh`) runs the first time an image starts. If the greeter is not up within 90 seconds and no real user has a session, it writes the image's digest to `/var/lib/katze/boot/bad`, runs `bootc rollback` and restarts. An image that showed its login screen once (`good`) is not checked again, and it never goes back onto an image in `bad`, so it cannot loop. `update-state.sh` does not offer the image, nor does `mode=auto` download it, while the registry still points at a digest in `bad`, and `katze-boot-undone.service` says at login what happened, until another image starts. It only sees a start that reaches `graphical.target`. Written after 2026-12-14, when an image with KDE half upgraded stopped at a black screen; tried in the test VM with a greeter that could not run (`docs/status/image-and-updates.md`), not on the XPS.
- **Signature policy:** `signing.sh` adds our registry and key to `policy.json`, whose default, from Universal Blue, is to reject. So a machine running the image checks our signature on every pull from `ghcr.io/ysantalla`, with or without `--enforce-container-sigpolicy`: on 2026-11-24 a plain `bootc switch` and a plain `bootc upgrade` were both refused when the key did not match. Only the first switch from stock Kinoite, whose own policy accepts anything, is not checked. `mise run switch` still passes the flag, which makes bootc refuse an origin whose policy would accept unsigned images (from bootc's documentation, not tried). **A key rotation therefore locks out every installed machine**: see `README.md`, "Rotating the signing key".

**`xps16-da16260` adds:** `libva-intel-media-driver` and `libva-utils` for hardware video decode (H.264, HEVC, VP9, AV1) on the Arc B390, which `kinoite-main` also ships today and stay listed so this machine keeps them, plus `powertop`, `lm_sensors`, `igt-gpu-tools` and `kernel-tools` (`turbostat`) to measure battery, temperature, GPU use and package power on this hardware. Its `build.sh` also adds Intel video and camera flags to the browser launchers, and makes the screen dim and turn off early for the OLED panel: off after 3 minutes on AC and 2 on battery, as PowerDevil defaults in `/etc/xdg/powerdevilrc` that a user can change. PowerDevil also runs `screen-rate.py` when it enters a power state, another default there: on battery the panel goes from 120 Hz to 60 Hz, and on AC back to the mode it had, unless the user picked another in between. On 2026-12-23 that was about 13 W against 19 W, with a load that changed between turns (`docs/status/xps16-da16260.md`). And it sets the power profile: performance on AC, balanced on battery and on a low battery (the owner, 2026-12-23), so the profile picked in the applet only lasts until the charger comes or goes.

It also carries two fixes adapted from `onuralpszr/xps-fedora` (commit `98e8400`), which reports both problems on an X7 358H. Neither is confirmed on this machine yet:
- **thermald:** a drop-in runs `thermald-wait.sh`, which waits up to 30 s for RAPL, coretemp and the `TCPU` zone, because thermald otherwise gives up on Panther Lake until the next boot.
- **Power profiles:** four `katze-xps-*` tuned profiles call `platform-profile.sh`, which sets Dell's thermal mode (`dell-pc`) and Intel's SoC power slider separately, since the legacy `platform_profile` only offers what both share. `build.sh` points `/etc/tuned/ppd.conf` at them and turns off `sysfs_acpi_monitor`. The image has `tuned-ppd`, not power-profiles-daemon, so there is no `powerprofilesctl`.

And the internal camera: `camera.py` (`katze-camera.service`, a user service) opens it through libcamera at 1440p, in a child process, since 1080p and less use a sensor mode that does not work and abort libcamera. It turns the picture over, scales it to 1080p, takes out some grain with the GPU's noise reduction (`denoise=32`) and offers it as one PipeWire camera, on only while an application uses it and off before a suspend. `60-katze-camera.conf` takes libcamera and the raw IPU7 nodes out of WirePlumber, where the abort restarted the sound, and the browser launchers get `WebRtcPipeWireCamera`. It needs no kernel module and no closed Intel library, unlike xps-fedora and Omarchy.

And the infrared camera's driver, `hm1092`, out of tree and signed with the owner's module key (enrolled as a MOK on this machine), in `/usr/lib/modules/<kernel>/updates`. `katze-hm1092.conf` keeps it from loading by itself. The user can open that camera's nodes, and no udev rule may change it: libcamera drops the normal camera too when one node of the graph is denied. So the driver only starts the sensor for a process with CAP_SYS_RAWIO. `ir-camera` (C, compiled in a stage of the Containerfile) reads it for root: `katze-ir-camera.socket` gives 5 seconds of PGM frames with the lamp on, which the reader, its time limits and `ExecStopPost` turn off. It runs on the XPS through face unlock (`docs/status/xps16-da16260.md`).

And face unlock on the lock screen, with that camera: `katze-face` (C, compiled in a stage of the Containerfile against the OpenVINO that dictation installs, plus its ONNX reader) finds the face with YuNet and describes it with SFace, both from opencv_zoo and pinned in `face/build.sh`, on the CPU. `sudo /usr/libexec/katze/katze-face add <user>` registers 5 frames each time (128 numbers each, no picture) in `/var/lib/katze/face/<uid>`, and `test` shows how close each frame comes. The lock screen runs PAM as the user, so it cannot read the camera: `/etc/pam.d/kde-fingerprint`, which kscreenlocker tries next to the password while its prompt is shown, runs `katze-face-check`, which asks `katze-face.socket` (anyone may ask, only about themselves: the service reads the uid from the socket, and only turns the camera on when logind has that user active at the screen, so another account gets "no" at once and cannot keep the camera busy). Two frames in a row with a cosine similarity of 0.5 unlock. Fedora's fingerprint stack is not used there, since this machine's reader has no libfprint driver, and `build.sh` changes the prompt's "(or scan your fingerprint on the reader)" to "(or look at the camera)", untranslated, with a warning if Plasma changes that text. A user with no face registered sees nothing new. Login, sudo and the disk do not use it. It works on the XPS's lock screen from the published image, also right after a suspend; other people, a photo, the dark and glasses are untested.

And voice dictation in Spanish on the NPU or the GPU: Voxtype (its ONNX binary has OpenVINO) with Intel's OpenVINO GenAI SDK, both pinned in `dictation.sh`, and Fedora's `intel-npu-driver`. Fedora's OpenVINO has no NPU plugin, and the SDK brings the NPU's compiler, so Intel's own driver package is not needed. The GPU needs `intel-opencl`, which brings clang and LLVM libraries. The NPU is the default, Voxtype goes on with the GPU and then the CPU without it, and `dictation-setup.sh gpu` or `npu` changes it. The model (`whisper-large-v3-turbo-int8`, 790 MB) is not in the image: `dictation-setup.sh` downloads it once for each user, checked by sha256, and `katze-dictation.service` waits for it. A compiled copy for the NPU (2.2 GB in `~/.cache/voxtype`) takes about four minutes to make, and a new Voxtype, OpenVINO or driver needs a new one: `dictation-model.sh` (`katze-dictation-model.service`) makes it at login, before the dictation service starts, removes the older copies and says so in notifications that stay in the history. It knows by `/usr/share/katze/dictation-versions`, the packages' versions and the device; anything else that changes the compiled copy is compiled by Voxtype at the first Meta+H, without a word, as before. Meta+H or the Copilot key starts and stops (`kglobalaccel`, through `dictation-toggle.sh`, which says so when the model is not ready). The Copilot key sends Meta+Shift+F23, which KDE cannot use in a shortcut, so `61-katze-copilot.rules` turns its F23 into `prog1` on the internal keyboard. The text is pasted with ydotool instead of typed, since ydotool has no á or ñ on a US layout. Settings are in `/etc/voxtype/config.toml`, which a `~/.config/voxtype/config.toml` replaces. `dictation-config.sh` makes that file as a copy that follows the image until the user changes it, because Voxtype's menu needs it: without it, "Enable History" writes to `/etc` and fails, and its settings would write a file without our engine. "Settings..." runs our `voxtype-configure-launcher` (Konsole), "History" opens Voxtype's own `voxtype-meetings-gtk4`, and the service has the alias `voxtype.service`, which the settings restart. Nothing said leaves the machine.

### Explicit non-goals

These are deliberate choices. Do not add them back without the owner asking:
- **The Docker engine** (`moby-engine`, `docker-ce`): Podman is the engine. `podman-docker` and `docker-compose` only give it Docker's commands.
- **libvirt / virt-manager / GNOME Boxes**: Incus handles VMs. Showing a VM's screen needs a viewer, which the image does not have yet (`docs/vm-viewers.md`).
- **Toolbx / Distrobox**: removed from `kinoite-main` on purpose; Incus handles containers.
- **Package layering on hosts** (`rpm-ostree install`): every change goes through the image.
- **Out-of-tree kernels in `base`.**
- **Compilers in `base`** (`gcc`, `make`, `cmake`): projects that need them run in an Incus container, because the owner wants a minimal base.
- **`mise` in the image:** it is installed per user with `curl https://mise.run | sh`.
- **Kernels, packages or modules from third-party projects** (xps-fedora's `.dellptl`, Omarchy's patches): they are references to audit. What is needed is ported by hand and built here.
- **More secrets software** (KeePassXC, 1Password, aws-vault, gitleaks): the owner wants secrets handled with what the image already ships, KWallet, `secret-tool`, OpenSSH and `ksshaskpass` (2026-11-08). See `docs/secrets-and-devbox.md`.

---

## 2. Repository layout

```
.
├── CLAUDE.md                          this file
├── README.md                          user-facing setup and usage guide
├── mise.toml                          local tasks + tool versions (cosign)
├── cosign.pub                         public signing key (committed, copied into the base image)
├── tests/smoke.sh                     checks a built image from the inside, in CI before publishing
├── tests/boot-test.sh, boot-test-guest.sh  start an installed image in QEMU and wait for the login screen (CI, base)
├── tests/check-pins.sh, check-kernel.sh  what pins.yml and kernel-watch.yml run
├── tests/update-pin.sh                what mise run pin runs: a pinned download's new version and sha256
├── tests/xps16-vrr.sh                 on the XPS: one boot with VRR through an edited EDID (results in docs/status)
├── tests/xps16-ir-buffers.py          on the XPS: whether a user's process reaches the infrared camera's buffers
├── tests/theme-screenshots.sh         what mise run theme:screenshots runs in the test VM
├── docs/
│   ├── how-it-works.md                the whole system with diagrams: layers, sources, CI to machine, updates, glossary
│   ├── status/                        what was tested and what was not, one file per subject
│   ├── xps16-plan.md                  the owner's plan for the XPS (partly done)
│   ├── xps16-checklist.md             checks to run on the XPS
│   ├── vm-viewers.md                  VM viewer research and the KRDC plan
│   ├── local-llm.md                   local language models on the XPS: findings and options (not implemented)
│   ├── secrets-and-devbox.md          plan for secrets, AI agents and per-project dev containers (firewall part done)
│   └── screenshots/                   the README's pictures (mise run theme:screenshots)
├── devbox/                            drafts for that plan: cloud-init and Incus profile of the dev image
├── .gitignore                         output/, bib/config.toml, cosign.key
├── bib/
│   └── config.example.toml            user for test VMs built with bootc-image-builder
├── .github/
│   ├── dependabot.yml                 weekly updates of the pinned GitHub Actions
│   ├── keys/ublue-os.pub              Universal Blue's public key, to verify kinoite-main
│   ├── scripts/rechunk.sh            splits a built image into layers that stay the same between builds
│   ├── scripts/prune-registry.py      what prune.yml runs: which builds to keep and which to delete
│   ├── scripts/sign-module.py         what module.yml runs next to the module key
│   └── workflows/
│       ├── build.yml                  orchestrator: lint → base → module → machine images
│       ├── pins.yml                   weekly: an issue when a download pinned in shell.sh or dictation.sh has a newer release
│       ├── kernel-watch.yml           weekly: an issue when the kernel or Fedora moves on something the XPS waits for
│       ├── module.yml                 the XPS's hm1092 module: build job without secrets, sign job
│       ├── prune.yml                  weekly: delete builds older than a month from GHCR
│       └── reusable-build.yml         build job: verify FROM → build → test → push to staging; sign job: cosign sign, verify, move tags
└── images/
    ├── base/
    │   ├── Containerfile
    │   ├── build_files/               build-time only, NOT shipped in the image
    │   │   ├── build.sh               entry point: packages, browsers, terminal, Katze theme, services, font cache
    │   │   ├── lock.sh                keeps dnf from upgrading what the image below ships (the same file in every image)
    │   │   ├── brave.sh               Brave Origin install + /opt workaround
    │   │   ├── chrome.sh              Google Chrome install + /opt workaround
    │   │   ├── browsers.sh            first-run browser preferences
    │   │   ├── signing.sh             signature policy: our registry only with our signature
    │   │   ├── shell.sh               Starship, Nerd Font (pinned, sha256) and terminal defaults
    │   │   ├── plasma-theme.sh        Katze Dark as the default, Katze Mono icons, fonts
    │   │   ├── tailscale.sh           Tailscale from its official repo
    │   │   └── packages.txt           extra RPMs, one per line
    │   └── system_files/              copied verbatim to / in the image
    │       └── usr/
    │           ├── bin/zed                runs the Zed Flatpak
    │           ├── libexec/katze/ setup.sh, flatpaks.sh, boot-check.sh, boot-undone.sh, update-*.sh (check, download, state, allowed, notify, changes), image-age.sh, desktop-entries.sh, icons.sh, katze-mono.py
    │           ├── lib/systemd/system/ katze-*.service / .timer
    │           ├── lib/systemd/user/  katze-update-notify.*, katze-update-announce.*, katze-update-remind.service, katze-image-age.*, katze-boot-undone.service, katze-desktop-entries.service, katze-icons.service
    │           ├── lib/tmpfiles.d/    katze-brave.conf, katze-chrome.conf, katze-flatpak-overrides.conf
    │           ├── share/polkit-1/rules.d/ 50-katze-update.rules
    │           ├── lib/environment.d/ 60-katze-docker-host.conf
    │           ├── lib/firewalld/zones/ katze-incus.xml, katze-laptop.xml, katze-tailscale.xml
    │           ├── lib/firewalld/policies/ katze-incus-out.xml, katze-incus-private.xml
    │           ├── share/katze/ flatpaks.list, zshrc, starship.toml, applications/, cosign.pub
    │           ├── share/containers/containers.conf.d/ 60-katze-compose.conf
    │           ├── share/konsole/     katze.profile, Katze.colorscheme
    │           ├── share/katze/katze-mono/ aliases.toml, glyphs/, README.md
    │           ├── share/plasma/desktoptheme/ katze
    │           ├── share/plasma/look-and-feel/ katze-dark, katze-light
    │           └── share/color-schemes/ KatzeDark.colors, KatzeLight.colors
    └── xps16-da16260/
        ├── Containerfile
        ├── build_files/
        │   ├── build.sh
        │   ├── lock.sh                    the same file as base's
        │   ├── dictation.sh               Voxtype and the OpenVINO GenAI SDK (pinned, sha256)
        │   ├── hm1092.sh                  builds the infrared camera's driver, unsigned (module.yml runs it)
        │   ├── ir-camera/                 the infrared camera's reader, in C
        │   ├── face/                      face unlock: katze-face, katze-face-check and the build stage's build.sh
        │   ├── hm1092/                    that driver, its audit and the public half of the module key
        │   └── packages.txt
        └── system_files/
            ├── etc/pam.d/kde-fingerprint      the lock screen's second way in: katze-face-check
            ├── etc/voxtype/config.toml        dictation settings, which ~/.config/voxtype/config.toml replaces
            └── usr/
                ├── libexec/katze/  thermald-wait.sh, platform-profile.sh, screen-rate.py, camera.py, dictation-setup.sh, dictation-config.sh, dictation-model.sh, dictation-toggle.sh
                ├── bin/voxtype-configure-launcher  "Settings..." in Voxtype's menu
                ├── lib/systemd/user/  katze-camera.service, katze-dictation.service, katze-dictation-model.service, katze-ydotoold.service
                ├── lib/systemd/system/ katze-ir-camera.socket, katze-ir-camera@.service, katze-face.socket, katze-face@.service
                ├── lib/systemd/system/thermald.service.d/ katze-wait-sensors.conf
                ├── lib/modprobe.d/    katze-hm1092.conf
                ├── lib/tmpfiles.d/    katze-face.conf
                ├── lib/udev/rules.d/ 61-katze-copilot.rules
                ├── lib/tuned/profiles/    katze-xps-powersave, -balanced, -balanced-battery, -performance
                ├── share/kglobalaccel/ katze-dictation.desktop (Meta+H and the Copilot key)
                └── share/wireplumber/wireplumber.conf.d/ 60-katze-camera.conf
```

### Build pattern (every image follows it)

1. A `ctx` stage (`FROM scratch`) holds `build_files/`. It is bind-mounted during the build, so build scripts **never end up in the image**.
2. `system_files/` is copied to `/` in `base` and in `xps16-da16260`. Scripts keep their executable bit from git.
3. `build.sh` runs with `/var/cache` as a cache mount and `/tmp` as tmpfs.
4. `bootc container lint` runs last. **It must pass.** Never remove it.

---

## 3. bootc filesystem rules (critical)

Most bugs in bootc images come from writing to the wrong place. Follow these rules in every change.

| Path | Behavior on update | Rule |
|---|---|---|
| `/usr` | Replaced from the image, read-only at runtime | **Our files go here**: binaries, scripts, units, data |
| `/etc` | 3-way merge: local edits are kept, new image defaults are merged in | Only defaults the user may override locally |
| `/var` | Persistent; **the image only seeds it on the first install** | Never rely on image content in `/var`; create it with `tmpfiles.d` |
| `/opt` | Symlink to `/var/opt` | RPMs that install here need the `brave.sh` pattern |
| `/home` | Symlink to `/var/home` | Never touch it from the image |

Concrete rules:
- **Scripts** go in `/usr/libexec/katze/`. **Units** go in `/usr/lib/systemd/system/` and are enabled in `build.sh`. **Static data** goes in `/usr/share/katze/`.
- **Runtime state** goes in `/var/lib/katze/`, created by the script that uses it or by `tmpfiles.d`.
- **Users and groups:** prefer `sysusers.d`. Groups from packages can live in `/usr/lib/group` (nss-altfiles), and those installed with `dnf5` during our build can land in the image's `/etc/group` instead, which is where `incus-admin` was. `usermod -aG` only works once the group is in `/etc/group` and `/etc/gshadow`. That is why `setup.sh` syncs `incus-admin`. Reuse that pattern for any new group.
- **RPMs that install into `/opt`:** follow `brave.sh`. Create a real `/opt`, install, move the result to `/usr/lib/<vendor>`, restore the `/opt -> var/opt` symlink, and add an `L` line in `tmpfiles.d`.
- **Every `dnf5 install` of a build runs between `/ctx/lock.sh on` and `/ctx/lock.sh off`,** which `build.sh` already does around everything. The lock holds each package the image below ships at its version, and the packages of KDE Frameworks, Qt and Plasma that it lacks at the version of their set. Fedora's repositories can be days ahead of `kinoite-main`: without the lock, a package of ours that needs the newer Qt upgrades part of KDE, and on 2026-12-13 that published an image with no login screen. With it, dnf installs the version of our package that fits (older ones are in `updates-archive`), or the build fails. Never answer such a failure with `dnf5 upgrade`: wait for upstream, or pin our package.
- **Third-party repos** added at build time must end up **disabled** (`enabled=0`). Updates arrive through the image, never from the host.

---

## 4. Naming conventions

| Thing | Convention | Example |
|---|---|---|
| Machine image | `<line><size>-<model>`, lowercase, from the vendor model | `xps16-da16260` |
| Our systemd units | `katze-<purpose>.service/.timer` | `katze-update.timer` |
| Our directories | `katze` namespace under `/usr/libexec`, `/usr/share`, `/var/lib` | `/usr/share/katze/flatpaks.list` |
| tmpfiles.d / sysusers.d | `katze-<purpose>.conf` | `katze-brave.conf` |
| Image tags | `latest`, `<fedora>`, `<fedora>-<YYYYMMDD>` | `45-20261201` |

The project was `bootc-images` until 2026-11-23. Its `bootc-` prefix shared a namespace with upstream bootc units such as `bootc-update-ca-trust.service`, which `katze-` avoids. The repository is `katze-os`; inside the image the name is `katze`. Images keep their names on GHCR, and `ysantalla` only names the GitHub owner and registry.

All code, comments, unit descriptions and docs are in **English**.

---

## 5. Common tasks

All local tasks are defined in `mise.toml` (`mise tasks` lists them). Building needs rootful `podman`, through `sudo`, which asks in a terminal.

**Build and test images**
```bash
mise run build base                 # build an image locally
mise run build xps16-da16260        # builds local base first if missing
mise run vm base                    # qcow2 disk → output/base/qcow2/disk.qcow2 (needs bib/config.toml)
mise run disk base anaconda-iso     # any disk type bootc-image-builder makes; `iso` is the installer
mise run iso xps16-da16260          # installer ISO
mise run clean                      # remove output/, after asking
```

**Test VM** (on a machine running the image it always runs with VNC: the image's QEMU has no window or sound)
```bash
mise run vm-up base                 # boot it, keeping its contents; --vnc in the background, --gl with OpenGL
mise run vm-view base               # its screen in KRDC (VNC 127.0.0.1:5906, password on the clipboard)
mise run vm-ssh                     # a shell inside, once sshd is on there (README, section 2)
mise run vm-down base               # shut it down cleanly
mise run vm-reset base              # erase its copy, after asking
mise run vm-incus base              # the same disk as an Incus VM (sudo incus)
mise run theme:screenshots          # previews of both themes and the README's pictures, from the running test VM
mise run icons:preview              # one picture of the icons in both themes; --set dark.tint=0.3 tries a look
```

**This machine**
```bash
mise run switch xps16-da16260       # switch to the published image, requiring its signature
mise run switch-local base          # switch to a local build (the name is required)
mise run power --load 60            # profile, RAPL limits, turbostat idle and under load → output/power/
sudo bootc status                   # running image, staged update, rollback
sudo bootc upgrade --check          # what katze-update.timer does: is there a newer image, and how big
sudo bootc upgrade && systemctl reboot
cat /run/katze/update-state         # what the update notice knows: available, downloading, failed, ready
sudo bootc rollback                 # back to the previous image on the next boot
journalctl -u 'katze-*' -b          # our services in this boot (--user for the user units)
```

**XPS features** (`README.md`, section 4, has the details)
```bash
/usr/libexec/katze/dictation-setup.sh           # download and compile the dictation model, once per user (npu or gpu)
sudo /usr/libexec/katze/katze-face add $USER    # register the face; `test` shows how close each frame comes
journalctl -u 'katze-face@*' -u 'katze-ir-camera@*' -n 20
tests/xps16-vrr.sh check                        # VRR: what the kernel and KWin see (the kit's other modes in its header)
```

**CI and GitHub**
```bash
gh pr checks <number> --watch       # a pull request's build
gh run list --workflow build.yml    # recent builds; `gh run view <id> --log-failed` for a failure
gh workflow run build.yml           # build and publish main now, without waiting for the daily run
gh workflow run kernel-watch.yml    # look for kernel changes now (pins.yml likewise)
tests/check-kernel.sh               # the same check, locally; nothing printed means nothing moved
tests/check-pins.sh                 # pinned downloads with a newer release
mise run pin starship               # move one to its latest release: version and sha256, nothing committed
```

### Add a package

1. Add one line to `images/<image>/build_files/packages.txt`.
2. Hardware-specific? It goes in the machine image, never in `base`.
3. Run `mise run build <image>` and confirm the build and the lint pass. While upstream is behind Fedora, dnf may install an older version than Fedora's newest (section 3, `lock.sh`).

### Add a font

RPM fonts need nothing else. A font installed by a script must exist before the `fc-cache -f` in `base`'s `build.sh`, or machines will not see it: `/usr` is read-only and its mtimes are 0, so the stale cache still looks valid. A machine image that installs one by script needs its own `fc-cache -f`. Running as root in a container hides this, so check with `tests/smoke.sh`.

### Add a Flatpak

Add its Flathub ID to `images/base/system_files/usr/share/katze/flatpaks.list`. `katze-flatpaks.service` installs it on the next boot whenever the list's hash changes. It only adds; it never removes.

For custom launch arguments, add a `.desktop` to `usr/share/katze/applications/` with `TryExec=/var/lib/flatpak/exports/bin/<id>` and `X-Katze-Managed=true`. Flatpak's exports come before `/usr/share` in `XDG_DATA_DIRS`, so `katze-desktop-entries.service` copies it to `~/.local/share/applications` at login. Files there without the marker are the user's and are never replaced. Flatpak overrides go in `katze-flatpak-overrides.conf`.

### Add a script or service

1. Script: `system_files/usr/libexec/katze/<name>.sh`, using `#!/usr/bin/env bash` and `set -euo pipefail`. It must be **idempotent** if it runs on boot.
2. Unit: `system_files/usr/lib/systemd/system/katze-<name>.service`.
3. Enable it in that image's `build.sh` (`systemctl enable ...`, or `systemctl --global enable ...` for units in `lib/systemd/user`).
4. Watch for ordering cycles: do not order a normal service `Before=` a socket unit (sockets start before `basic.target`).
5. Do not make a long boot task `Type=oneshot` under `multi-user.target`: the boot would wait for it. `katze-flatpaks.service` uses `Type=exec` for that reason.

### Add a new machine

1. `cp -r images/xps16-da16260 images/<model>` and strip it down to what the new hardware needs.
2. Add a job to `.github/workflows/build.yml` with `needs: base`, mirroring the XPS job.
3. Add a `case` for it in `tests/smoke.sh`: an unknown name fails the build.
4. Update the image table in `README.md` and in this file.

### Bump the Fedora version

`FEDORA_VERSION` appears in **four places**. Change them together, in one commit:
- `images/base/Containerfile`
- `images/xps16-da16260/Containerfile` (and any other machine image)
- `.github/workflows/build.yml` (each job's `fedora_version`)
- `mise.toml` (`[env]`)

---

## 6. CI/CD

- **`build.yml`** runs on push to `main` (excluding `*.md` and `docs/`), on pull requests, daily (the cron says 08:30 UTC, after Universal Blue's builds, but GitHub starts scheduled runs hours late: between 16:18 and 20:27 UTC in November 2026), and on manual dispatch.
- **`base`** is built first. Machine images use `needs: base` and build `FROM` the base that was just pushed.
- **The `FROM` image is verified before each build:** `kinoite-main` against `.github/keys/ublue-os.pub`, and our `base` against `cosign.pub`. It is pulled by digest, and the build steps use `--pull=never`, so the build uses the verified copy. If Universal Blue rotates its key the build fails: replace the key with `/etc/pki/containers/ublue-os.pub` from the new image, after checking it against `cosign.pub` in `ublue-os/main`.
- **Every image is rechunked** after the build, by `.github/scripts/rechunk.sh`: the image's own rpm-ostree, with `--previous-build` pointing at the published tag, so packages keep their layers. It passes the labels again, since `--rootfs` drops them. The result is an OCI directory and is pushed with `skopeo`: **never with `podman push`**, which drops the annotations that the next build needs to keep the layout (the script fails without them). What is pinned and not from an RPM gets its own layer with the `user.component` attribute (`component` in the XPS's `build.sh`).
- **`squash: false`** stays on the build steps. `buildah-build` v3 squashes by default, which would make machines download the whole image on every update.
- **One build date per run,** set by the `lint` job, so tags match across images.
- **`main` is protected:** no force-pushes or deletion, and pull requests need `lint` and `base / build` to pass. The owner can still bypass it.
- **`lint`** runs first and blocks publishing: `shellcheck`, TOML, and `cosign.pub` matching the copy in the image.
- **A pull request of documentation only** (`docs/` and the Markdown files at the root) builds no image: `lint` runs, and `base / build` reports as skipped, which satisfies the required check. A `README.md` under `images/` is shipped in the image, so it builds.
- **On pull requests,** nothing is pushed and the `sign` job is skipped, so a change to that job is first exercised on `main`. The `base` job also builds `xps16-da16260` FROM its local base, so machine changes are validated. A new machine image has to replace that name or add its own step.
- **`tests/smoke.sh`** runs inside each built image before it is pushed. Add a check there when you add something that must stay true. It runs `ldd -r` on every program that uses Qt or KDE Frameworks and asks for one version of Frameworks, of Plasma and of Qt's core, so an image with KDE half upgraded fails here.
- **`base` is started in a VM before it is published** (`boot_test: true`): the build installs it on a disk with `bootc install to-disk`, and `tests/boot-test.sh` starts it with KVM and waits for the greeter and for no failed `katze-*` unit. The guest's script and unit reach systemd as SMBIOS credentials, so the image carries nothing for it. Machine images are not started: they need their hardware.
- **`upstream-age`,** a job of `build.yml` on `main`, keeps one issue open while `kinoite-main` is more than two days old. Our images then stop following Fedora for everything upstream ships, and a build can fail when one of our packages has no version that fits.
- **`pins.yml`** runs on Mondays: `tests/check-pins.sh` compares the versions pinned in `shell.sh` (Starship, Nerd Fonts) and `dictation.sh` (Voxtype, OpenVINO GenAI) with their latest releases, and the workflow keeps one issue open while any is behind. It changes no file: `mise run pin <name>` (`tests/update-pin.sh`) writes the new version and checksum on a checkout, one pull request each. The workflow does not open those pull requests itself, which would need the repository to let Actions create them and a token whose pull requests start `build.yml`.
- **`kernel-watch.yml`** runs on Mondays: `tests/check-kernel.sh` looks for what the XPS waits on: VRR on its panel (the EDID parser reading DisplayID's Adaptive-Sync block, an EDID quirk for the LG panel, or a second Intel quirk for the DA16260, in Linux master and drm-tip), a `VIDEO_HM1092` driver in master or the media tree's `next`, Linux 7.4 in Fedora 45's updates, and Fedora bug 2563275 (the camera's rotation) leaving `NEW`. It opens one issue per subject the first time, with the steps to follow, never reopens one the owner closed, and changes no file. A new subject is a key in that script.
- **`prune.yml`** runs on Mondays and deletes old builds from GHCR with `.github/scripts/prune-registry.py`: dated tags older than 30 days (the newest seven always stay), untagged manifests, and the signatures of what is gone. `latest`, `staging` and the Fedora tag are never touched, nor anything from the last two days. Started by hand it only lists, unless asked to delete.
- **Actions are pinned by SHA** and Dependabot proposes updates. CI's cosign stays on 2.x (`cosign-release`, independent of the installer action's version), because enforcing machines were tested against its `.sig` format. `mise.toml`'s cosign 3.x is only for local key generation.
- **`reusable-build.yml`** has two jobs. `build` verifies the `FROM` image, builds with buildah and pushes to the `staging` tag on GHCR using `GITHUB_TOKEN` (the owner is lowercased). `sign` signs that digest with cosign and verifies the signature with `cosign.pub`, so a bad key fails the run. Only then does it move `latest`, `<fedora>` and the dated tag to that digest with `skopeo copy --preserve-digests`. Machines never follow `staging`.
- **The signing key is only in the `sign` job.** `SIGNING_SECRET` and `COSIGN_PASSWORD` are secrets of the `signing` environment, which only the `main` branch can use, so a pull request or a manual run on another branch cannot sign, even if it edits the workflow. The `build` job runs code from outside this repo (RPM scriptlets, the image's own rpm-ostree) and never sees the key. Keep both secrets out of the repository-level secrets.
- **`module.yml`** builds the infrared camera's driver for the kernel of the base just published and signs it. The `build` job runs the compiler and has no secrets; the `sign` job has `MODULE_KEY` and `MODULE_KEY_PASSWORD` from the `signing` environment and only runs openssl through `sign-module.py`, whose output is the same as the kernel's `sign-file`. It signs what the build job left, so a compromised build could get a module signed that the owner's machine accepts. The machine image is built without the module when this fails, or when its kernel does not match: the build log has a warning and `tests/smoke.sh` a note. Pull requests only compile it.
- **Only `main` publishes.** A pull request, or a manual run on another branch, builds and tests without pushing.
- **Images are public** on GHCR, so machines pull without credentials.
- **The repo is public,** so GitHub disables the schedule after 60 days without repository activity, and hosts would silently stop getting updates. Re-enable the workflow if GitHub warns about it.

A failed build, test or signature never reaches a machine: `latest` only moves after the signature is verified. A failure while moving the tags can leave them on different digests, all signed.

---

## 7. Validation checklist

Run these before considering a change done. Never claim something was tested if it wasn't.

```bash
# Shell and Python, as CI's lint job does (shellcheck is not in the image: podman run docker.io/koalaman/shellcheck:v0.10.0)
shellcheck tests/*.sh images/*/build_files/*.sh images/*/build_files/*/build.sh \
  images/*/system_files/usr/libexec/katze/*.sh images/*/system_files/usr/lib/tuned/profiles/*/script.sh \
  images/base/system_files/usr/bin/zed
git ls-files -z '*.py' | xargs -0 python3 -c "import ast, sys; [ast.parse(open(f).read(), f) for f in sys.argv[1:]]"

# Workflows and TOML
python3 -c "import yaml,glob; [yaml.safe_load(open(f)) for f in glob.glob('.github/workflows/*.yml')]"
podman run --rm -v "$PWD:/repo:ro,Z" -w /repo docker.io/rhysd/actionlint:latest   # optional, stricter
python3 -c "import tomllib; tomllib.load(open('mise.toml','rb')); tomllib.load(open('bib/config.example.toml','rb'))"

# Units (on a systemd host)
systemd-analyze verify images/base/system_files/usr/lib/systemd/system/katze-*

# Real test: build, then boot it in a VM
mise run build <image>
mise run vm <image>
```

On a machine running the image:

```bash
sudo bootc status                # current image + rollback target
rpm-ostree status                # must show no LayeredPackages
systemctl --failed               # nothing from katze-*
systemctl list-timers katze-update.timer
id -nG                           # does not include incus-admin
vainfo | grep iHD                # xps16-da16260 only
```

---

## 8. Safety rules

- **Never commit `cosign.key`**, `bib/config.toml`, or any credential. Only `cosign.pub` is committed.
- **Never remove `bootc container lint`** from a Containerfile.
- **Never use `:latest` for the upstream base.** Pin `FEDORA_VERSION`.
- **`katze-boot-check.service` is the one thing here that restarts a machine by itself,** and only away from an image that never showed its login screen. Ask the owner before widening what it reacts to.
- **Never add a second updater.** `build.sh` disables `rpm-ostreed-automatic.timer` and `uupd.timer` on purpose. `bootc-fetch-apply-updates.timer` comes disabled upstream and reboots the machine, so keep it that way. The update notification only announces.
- **Nothing downloads an image unasked,** unless the machine has `mode=auto` in `/etc/katze/update.conf`. Do not add a `bootc upgrade` without `--check` to a timer, and keep the polkit rule to the one unit and to `start` and `stop`. `flatpak-system-update.timer` from upstream stays, because it only updates Flatpaks.
- **Never run `rpm-ostree install`** (layering) on hosts as a fix. Fix it in the image.
- **Never write into `/var` or `/home` from a Containerfile.**
- **Ask the owner before:**
  - swapping the kernel
  - touching Secure Boot / MOK
  - changing signing policy (`/etc/containers/policy.json`)
  - removing an image
  - force-pushing
  - anything that could stop a machine from booting or updating.
- **Keep changes small and in separate commits.** Image changes are easy to roll back on the host, but CI history is how the owner audits what changed.

---

## 9. Hardware context: `xps16-da16260`

| Component | Detail |
|---|---|
| Model | Dell XPS 16 (2026), DA16260, board 0W09YJ |
| CPU | Intel Core Ultra X9 388H (Panther Lake H), 16 cores |
| GPU | Intel Arc B390 (Xe3), `xe` kernel driver, Mesa |
| Display | 16" tandem OLED, 3200×2000, 20–120 Hz VRR |
| Memory / storage | 64 GB LPDDR5X-9600 (soldered), 1 TB NVMe |
| Reference project | [onuralpszr/xps-fedora](https://github.com/onuralpszr/xps-fedora) (COPR `thunderbirdtr/xps-fedora`, `kernel-*.dellptl`) |

Panther Lake is new hardware. Prefer upstream Fedora kernel and Mesa support, and add workarounds only when something is confirmed broken.

### Kernel options

Reviewed on 2026-11-04, when the image had Fedora's 7.2.15. The owner does not want a kernel swap for now, so do not propose one unprompted. Linux 7.4 was at rc1 and arrives through the daily build once Fedora ships it.

Fedora's kernel came through the daily build with no change here: 7.3.3 in the `45.20261111` image, 7.3.4 on the XPS on 2026-11-25, and 7.3.5 in Fedora 45's updates the same day. The other rows were not checked again, so their versions are from 2026-11-04. `kernel-watch.yml` says when Fedora 45 reaches 7.4.

| Option | Version seen | Notes |
|---|---|---|
| Fedora `updates` | 7.3.5 (2026-11-25) | Default. No extra work |
| Fedora Koji build | 7.3.1-200.fc45 | Built by Fedora, but pinned by hand and gets no patches until bumped. Now older than the default |
| `@kernel-vanilla/stable` COPR | 7.3.1 | Needs an owner MOK, or Secure Boot off |
| `@kernel-vanilla/mainline` COPR | 7.4 pre-release | Too risky for the main machine |
| `thunderbirdtr/xps-fedora` COPR | 7.2.15 `.dellptl` | Ruled out by the owner on 2026-11-23. Still on 7.2.15 on 2026-11-21. See below |

The research of 2026-11-21 found two upstream commits that name the DA16260 (a Panel Replay quirk, in 7.2 and later, and a fix in 7.4); nothing names the 388H. It also found the 7.4 items below in commits of v7.4-rc3, and Fedora 45 on 7.3.4. Links and the checks that follow from them are in `docs/xps16-checklist.md`. The 7.4 items: IPU7 and IPU7.5 support in the IPU6 driver, Intelligent Bias Control v3 for Xe3, and GPU cold reset recovery.

### `xps-fedora` (`.dellptl`)

The project documents this model on board 0VRKYR with an X7 358H, not the 388H, so confirm its findings on this machine first. It reports, on stock Fedora: VRR not detected, PSR glitches and link errors, RGB camera with raw nodes only, and no IR camera driver. Audio, Wi-Fi, Bluetooth, touchpad and keyboard light work. It is a small project, apparently with one maintainer.

It targets a Fedora install using `dnf`, signing kernels and modules locally with an akmods key, which does not fit a read-only `/usr`. The owner decided against its `.dellptl` kernel on 2026-11-23 (section 10): it is a reference to audit, and anything needed from it is ported by hand and built in this repo. The thermal and power fixes in section 1 came from its `dell-xps-ptl-config`.

---

## 10. Roadmap

Implement these one at a time, each in its own commit. Items 1 to 3 are for `xps16-da16260`; 4 and 5 are `base`.

1. **Verify on hardware** (mostly done). `docs/status/` has what was tested, and `docs/xps16-checklist.md` what is left: overnight suspend and battery drain, sound and the displays after resume, the other power profiles, AV1 in Chrome, Wi-Fi 7, an Incus VM, and the face unlock cases (another person, a photo, the dark, glasses).
2. **auto-boost service** (on hold). The idea: raise PL1 on AC under load. Measured on 2026-11-25 (`mise run power --load 60`, AC, performance): PL1 41 W and PL2 65 W, 64.6 W for 26 s, then a steady 31.6 W, below PL1, held by something other than RAPL. The owner is content with that ("creo que está bien así"), so nothing is planned. `docs/xps16-checklist.md` has the case against a load-polling daemon, if it comes back.
3. **IR face unlock** (done, 2026-11-26). Our trimmed `hm1092` driver, built and signed with the owner's MOK in CI (`module.yml`), the root-only reader `ir-camera`, and `katze-face` on OpenVINO, on the lock screen only (Howdy was dropped: not in Fedora, needs dlib). Works from the published image, also after a suspend. Open: other people, a photo, the dark, glasses, and the user's reach into the camera's buffers, confirmed on 2026-12-08 (section 10.1). The IPU7 webcam and Intel ISH have no plan. **Ask before changing anything around the module key:** it touches Secure Boot and MOK.
4. **Secrets and per-project dev containers** (partly done). Researched on 2026-11-08: `docs/secrets-and-devbox.md` has the decisions, the test plan and the repo changes. Done: the `katze-incus` zone with `katze-incus-out` and `katze-incus-private` (instances reach the internet, not the host, the LAN or the tailnet), and nobody in `incus-admin` (Incus with `sudo`). Not done: the `devbox` image and task, the restricted Incus project per user (its section 8.2), and the secrets audit task.
5. **Rechunk** (done for `base` on 2026-11-07, for the XPS and with a layout that is kept since 2026-12-24). Between daily builds the XPS downloaded 0.8 to 1.8 GB, since `podman push` dropped the annotations and each build made a new layout. Still to measure: the download with the new one, and whether the initramfs (250 MB) is the same between builds and worth keeping apart (`docs/status/image-and-updates.md`).
6. **Local language models** (idea, noted on 2026-11-26). xps-fedora runs gpt-oss-20b and Qwen3-30B-A3B on the Arc GPU through Vulkan; the GPU can use 3/4 of the RAM, about 48 GB here. The favoured way is Ollama's own container under rootless Podman, not an image change. Findings, options and the test to run first: `docs/local-llm.md`.

### 10.1 Audits

Three so far: `audit-fixes` (#19), `audit-round-2` (#21), and a security review on 2026-11-25. That review found no way past PAM, no uid spoofing and no memory bugs in the root services, and led to: nobody in `incus-admin`, face unlock only for the user at the screen, CI linting every script, SHA-pinned actions required, Dependabot alerts on, and the old MOK key deleted. Its last open question was answered on 2026-12-08 with `tests/xps16-ir-buffers.py`: a process of the user at the screen can map the IPU7 capture buffers while `ir-camera` streams, read the frames and write into them. The reader already takes each frame in one pass into its own memory, so this cannot corrupt it, but that process can see the infrared picture and can make the face check answer yes or no for that same user. `ir-camera` now reads into buffers that only it holds (dma-bufs from `/dev/dma_heap/system`), and with them the probe's `mmap` is refused, also from the image through `katze-ir-camera@.service` (2026-12-09). `docs/status/xps16-da16260.md` has the details.

### Status and plans

- **What was tested and what was not:** `docs/status/`, one file per subject (its `README.md` lists them). Read the subject's file before saying something works, and add to it when something is tested.
- **The owner's plan for the XPS** (first day, encryption, swap, battery, voice dictation): `docs/xps16-plan.md`. Secure Boot, disk unlock with TPM and PIN, the screen timeouts and voice dictation are done; swap and battery are not.
- **Checks to run on the XPS:** `docs/xps16-checklist.md`. Its first section is what to do after the image of 2026-12-09: start there.
- **VM viewers,** and how to test images on a machine running the image: `docs/vm-viewers.md`.

### Decisions by the owner

**Image tag (2026-11-05):** hosts use `:latest`. A Fedora upgrade still only happens when `FEDORA_VERSION` changes here.

**Incus at boot (2026-11-06):** `incus-startup.service` stays disabled. Instances are started by hand: Incus is meant for running large stacks with resource limits, so they cannot starve video calls, and nothing needs to start at boot.

**Firewall (2026-11-07):** the default zone is `katze-laptop`: DHCPv6, mDNS, KDE Connect, and TCP 7236 and 7250 for GNOME Network Displays, which the owner also uses away from home. Trusted home networks are set to `FedoraWorkstation` by hand. `tailscale0` is in `katze-tailscale`, which accepts everything. It is the default zone on the XPS, and Incus forwarding was tested in a VM (`docs/status/incus-and-network.md`); KDE Connect, Network Displays and Tailscale through it are untested. The Network Displays ports come from Miracast, not from its documentation.

**VM viewer (2026-11-06):** KRDC, KDE's own viewer, once it ships with SPICE. The image has no VM viewer until then. See `docs/vm-viewers.md`.

**Secrets and agents (2026-11-08):** no new software for secrets; KWallet stays the Secret Service provider; AI agents run in an Incus container per project, with one Claude Code account each; one minimal `devbox` image for every project. Details in `docs/secrets-and-devbox.md`.

**Camera for video calls (2026-12-05):** the internal one is enough, no USB webcam. In Google Meet on Chrome it looks grainy in a dim room on the laptop's screen and fine on a phone.

**VRR on the XPS (2026-11-25):** wait for the kernel. The panel can do 20 to 120 Hz, tried for one boot with an edited EDID, but keeping that EDID would mean regenerating the initramfs in the machine image (about 240 MB more in every daily update) for a file that only fits this panel. `kernel-watch.yml` says when a kernel change could fix it. Details in `docs/xps16-checklist.md`, "VRR".

**Update notice and pinned downloads (2026-12-09):** the update notice stays a normal notification, not a critical one, which would show through Do Not Disturb during a call; it is already in the history and comes back every day. `pins.yml` keeps opening an issue and no pull requests (#105, closed): that needs Actions allowed to create pull requests, write access to the code and a personal token for their checks, for four downloads that `mise run pin` moves and that are worth trying by hand.

**Updates on demand (2026-12-16):** the timer only looks for a new image, and the download starts from the notice's Download button, since downloading every daily build by itself does not suit connections that drop or charge by the GB. The owner chose this over stricter conditions for the automatic download, over one button that downloads and restarts, and over a Plasma widget. The download needs no password, the default is to ask on every machine, and an available update is said once per version.

**Upstream's Remix base (2026-12-16):** the image follows `kinoite-main` onto Fedora's Remix images as it is, without Firefox and with generic logos. Nothing of Fedora's that it dropped is added back unless the owner asks.

**Pending:**
- The open questions in `docs/secrets-and-devbox.md`, section 10: password manager, a FIDO2 key, IAM Identity Center, which projects keep their development credentials in Parameter Store, and cloned or mounted code in project containers.

---

## 11. References

- bootc: <https://bootc-dev.github.io/bootc/>
- Fedora bootc docs: <https://docs.fedoraproject.org/en-US/bootc/>
- Universal Blue image template: <https://github.com/ublue-os/image-template>
- bootc-image-builder: <https://github.com/osbuild/bootc-image-builder>
- mise tasks: <https://mise.jdx.dev/tasks/>
- Brave Origin on Linux: <https://brave.com/origin/linux/>
