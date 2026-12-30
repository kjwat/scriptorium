# Scriptorium

Linux/macOS upstream. FreeBSD uses [scriptorium-freebsd](https://github.com/kjwat/scriptorium-freebsd); do not install this source tree on FreeBSD.

A reproducible command-line writing environment for SimpleSuite and related
terminal tools.

`install.sh` installs package dependencies, clones or updates
[SimpleSuite](https://github.com/kjwat/simplesuite), builds it, installs the
binaries into `/usr/local/bin`, links Scriptorium-managed dotfiles, and prepares
the local shell environment. It also establishes **Keelan's Networking
Trident** in the same run: SimpleServe for the intranet, Tailscale for the
encrypted extranet, OpenSSH client and daemon access, and the `setup-server`
entry point for the public website. The Trident supports Debian/Ubuntu, Fedora,
Arch, Alpine, Void, openSUSE Tumbleweed, FreeBSD, and macOS.

The same installation builds and installs SimplePlay, its `simpleplay-core`
audio engine, and SimpleTerm through their standalone installers, including
desktop launchers and assets. SimpleFLAC, SimpleRadio, SimplePod, SimpleCal and
SimpleClock use the headless engine. On macOS the player installation is
headless; SimpleTerm includes its native app launcher. The package step supplies
their GTK/VTE, FFmpeg, SDL, subtitle and synthesizer dependencies.

Linux installs include SimpleAstro, its offline reading database, desktop
launcher and icon. Run `astro` in Bash. First launch asks for birth details
and location. The installer leaves existing charts and Watch lists alone.
For a targeted repair with dependencies already installed, run
`SIMPLESUITE_PROGRAM_FILTER=simpleastro ./scripts/install-simplesuite.sh`.

Linux installs include SimpleTranslate, its GTK4 desktop launcher, icon and manual.
The Debian/Ubuntu package phase checks the Python readers, Secret Service bindings
and Tesseract language packs. On other Linux distributions provision those
dependencies before installing. The installer adds `translate` to the usual shell
aliases. Run `translate` or `translate book.epub` in a new Bash session.
For a targeted application repair, run
`SIMPLESUITE_PROGRAM_FILTER=simpletranslate ./scripts/install-simplesuite.sh`.
Existing books and API preferences remain in the user's XDG directories.

Mainline SimpleSuite programs, including SimpleMail, SimpleVol, and its
`simplevol-audio` helper, belong in `/usr/local/bin`; `~/.local/bin` is for
personal utilities. Shared SimpleSuite assets belong in
`/usr/local/share/simplesuite`. Filtered app installs also update the system
uninstaller and command manifests. `burn.sh` uses that system uninstaller and
removes the installed runtime assets along with the programs.
The installers reject destinations under `~/.local`; an administrator
authentication failure stops the system installation without a user-local
fallback.

## Keelan's Networking Trident

- **Intranet:** SimpleServe clients discover and mount shares; explicitly
  promoted servers also publish them over NFS/SMB.
- **Extranet:** Tailscale carries those same shares over the encrypted tailnet.
- **Website:** `setup-server` provisions Caddy, the local Stripe fulfillment
  worker and purchase-recovery mail, blog sync, and the Cloudflare tunnel using
  Scriptorium-owned recovery code and the site payload in `~/website`.

Every participating client and server also receives both the OpenSSH `ssh`
client and `sshd` daemon. Linux package families install their native OpenSSH
packages; FreeBSD and macOS use the copies supplied by the operating system.
Scriptorium leaves SSH keys, daemon policy, and service activation at the
platform package defaults.

Scriptorium installs the first two prongs, OpenSSH, and the website bootstrap.
Run `setup-server` only on a machine intended to serve
`keelanwatlington.com`. A fresh interactive installation starts with client
mode and offers that full server promotion at the end. Declining leaves a
mount-only client and prints the same `setup-server` command for later.

When `setup-server` is run on an existing server, its first question offers a
safe return to client mode before it pulls or changes the website checkout.
Demotion creates a protected backup of store/tunnel state, stops and disables
the website stack, withdraws SimpleServe-managed NFS/SMB exports and boot
mounts, and preserves client mounts, the checkout, data, and installed packages
for a later promotion. `setup-server --client` selects that path directly.

## First Run

```sh
git clone https://github.com/kjwat/scriptorium.git
cd scriptorium
./install.sh
```

The default SimpleSuite repository is private. For a new installation,
use a GitHub account with read access to `kjwat/simplesuite`. Supply a
token with repository contents read permission at the GitHub prompt if
Git is not already authenticated. Unattended installs require working
Git credentials in advance.

At either GitHub credential prompt, press Enter to skip setup and keep existing
credentials and credential-helper settings. A new PAT is stored only when you
explicitly supply one; entering a username does not require replacing a token.

Run this from an interactive shell. `install.sh` detects Linux distributions,
FreeBSD, and macOS automatically. Linux and FreeBSD package installation needs
either a root shell or working `sudo`; macOS needs Homebrew and Apple Command
Line Tools. A base Alpine installation needs Bash provisioned separately. Bash users
receive `~/.bashrc` setup, and zsh users receive matching `~/.zshrc` setup.
When an interactive installation finishes, it starts a configured shell so
commands such as `words` and `simplewords` work immediately. An unattended
installation instead prints the shell file to source before using the commands.
On FreeBSD, Linux, and macOS, the installer asks one networking question:
`Join Keelan's Networking Trident?` Answering yes creates a **client**. It
installs discovery/mount dependencies and both OpenSSH programs, installs
Tailscale, and updates the SimpleServe client while preserving the SimpleOS
daemon. Client mode is
enforced: `simpleserve share` is rejected and NFS/Samba publishing services
are not installed or enabled. Answering no leaves any existing networking
installation untouched.

An existing `/etc/simpleserve-role` is preserved automatically, so rerunning
Scriptorium on a server cannot silently demote it. Pre-role legacy server
installs are also recognized as servers. For unattended installs, set
`SCRIPTORIUM_NONINTERACTIVE=1` and choose
`SCRIPTORIUM_NETWORK_ROLE=client`, `server`, or `none`. The older
`SIMPLESUITE_INSTALL_SIMPLESERVE=1|0` switch remains compatible, but `1` now
preserves an existing role and otherwise selects the safe client default.
Server publishing is enabled only by an explicit `server` role or
`setup-server` promotion.

Tailscale follows the Trident choice automatically; there is no second prompt.
It uses only package sources already configured by the owner, subject to the
[dependency safety policy](INSTALLER-AUDIT.md), then enables the daemon through systemd, OpenRC,
runit, FreeBSD rc.d, or the supported macOS Homebrew/app path. It verifies a
live `100.64.0.0/10` address before SimpleServe is built. If the machine is
already connected, the hard no-op path does not touch its package database,
service, node identity, or preferences, and `tailscale up` is not run again. A
new interactive machine prints a browser login URL that can be approved from
any device.

For a completely unattended run, create a one-off or otherwise appropriately
scoped auth key in the Tailscale admin console, place it in a protected file,
and pass its absolute path:

```sh
SCRIPTORIUM_NONINTERACTIVE=1 \
SCRIPTORIUM_NETWORK_ROLE=client \
SCRIPTORIUM_INSTALL_TAILSCALE=1 \
SCRIPTORIUM_GIT_NAME='Your Name' \
SCRIPTORIUM_GIT_EMAIL='you@example.com' \
TAILSCALE_AUTH_KEY_FILE=/private/tailscale-auth.key \
./install.sh
```

The Git name and email variables are optional when a global Git identity is
already configured. Unattended mode skips the optional GitHub PAT and Gmail
setup, disables Git credential prompts, does not start a shell at the end, and
uses non-prompting package-manager/sudo flags. Run it as root or configure
passwordless `sudo` for the required commands; otherwise it fails instead of
waiting for a password.

The key is passed through Tailscale's `file:` mechanism and is never copied to
Scriptorium, shell history, or the process command line. `TAILSCALE_AUTH_KEY`
is also accepted for ephemeral provisioning and is removed from the installer's
environment before unrelated child processes run. Set
`SCRIPTORIUM_INSTALL_TAILSCALE=0` for a LAN-only installation. New nodes default
to `TAILSCALE_ACCEPT_DNS=0`, matching the current server and leaving system DNS
alone; set it to `1` if tailnet DNS should replace that behavior. An optional
`TAILSCALE_HOSTNAME` supplies an explicit MagicDNS machine name.

### Two-machine fresh start

On the writing machine, run `./install.sh`, join the Trident, then connect to
the server's advertised drive:

```sh
simpleserve connect
```

With one discovered share, `connect` asks for confirmation; with several, it
shows a numbered choice. The selected share is mounted under
`~/SimpleServe/SERVER/SHARE` and remembered across restarts. The writing
machine remains unable to publish files.

While the client is at home, SimpleServe prefers the server's LAN address but
also remembers and probes its Tailscale address. If the LAN route disappears,
the daemon safely releases the stale managed mount and reconnects the same
`~/SimpleServe/SERVER/SHARE` path over NFSv3 through Tailscale. Returning home
restores LAN preference. `simpletrident` reports each remembered fallback as
ready or unreachable, so a connected Tailscale client alone is not treated as
proof that remote files are available.

On the machine that will host `keelanwatlington.com` and `watlingtonediting.com`,
run `./install.sh`, join the Trident, and then run the installed command after
GitHub access is ready:

```sh
setup-server
```

`setup-server` safely clones or fast-forwards `~/website`, installs any missing
server-only NFS/Samba dependencies, and explicitly promotes SimpleServe to
`server (publish + mount)` before touching website services. Scriptorium's own
idempotent provisioner then configures Caddy, Cloudflare Tunnel, the local
Stripe fulfillment and purchase-recovery mail service, generated-blog checks,
protected local state, and final local/public health verification. The website
checkout supplies site content and runtime programs only; `setup-server` never
executes provisioning code from that checkout. SMTP provider credentials remain
in the protected `store.env`; reruns and server-state backups preserve them. It
refuses to update a dirty website checkout. The
website prong uses systemd on Debian/Fedora/Arch/openSUSE,
OpenRC on Alpine, runit on Void, rc.d on FreeBSD, and launchd on macOS. An
unchanged rerun rewrites no managed file and restarts no healthy service.

For the remotely managed Cloudflare tunnel, setup reads the account and tunnel
identity from the protected connector token and reconciles the public ingress
for both domains, including their `www` hostnames, to
`http://localhost:8080` through Cloudflare's tunnel-configuration API. It also
reconciles only those four exact DNS names to the connector's canonical
`<tunnel UUID>.cfargotunnel.com` CNAME target through Cloudflare's zone API.
The first run accepts a Cloudflare API token with **Account / Cloudflare Tunnel
/ Edit**, **Zone / Zone / Read**, and **Zone / DNS / Edit** for
`keelanwatlington.com`, stores it as protected migration state, and reuses it
to verify or repair the tunnel and literary-domain DNS on later runs. A separate
token with **Zone / Zone / Read** and **Zone / DNS / Edit** for
`watlingtonediting.com` is accepted at a hidden prompt, through
`--editing-api-token-file FILE`, or as `WATLINGTONEDITING_API_TOKEN`. It is stored
root-only at `/etc/cloudflared/watlingtonediting-api.token`; the original
`/etc/cloudflared/keelanwatlington-api.token` is reused without broadening its
scope. The editing token is used only for its own zone's DNS. Existing unrelated
DNS records and Cloudflare private-network routes are left untouched.

Caddy serves the literary site and store from `~/website` and the two editing
hostnames from `~/website/business`. Local verification checks the actual
business-page content and private-file restrictions; public verification requires
all four HTTPS addresses and store health to pass.

If a zone is not visible to its designated token, setup names that zone and
stops. Verify the account, Zone Read, and DNS Edit access for that domain;
provide its credential using the appropriate token-file option while keeping
the other domain's credential unchanged. No DNS record needs to be edited in
the Cloudflare dashboard.

After promotion, register each local filesystem the server should expose, for
example `simpleserve share /media/T7 --name Writing`. Server mode can also
mount shares from another Trident server.

When replacing the current website host, first make its protected migration
bundle with `~/scriptorium/scripts/backup-server-state.sh /private/path`,
then run `setup-server --state-backup /private/path` on the new machine. This
restores its Stripe/order state and either its protected replica token or its
locally managed tunnel credentials in the same pass. For a remotely managed
tunnel, the bundle also carries both protected domain API tokens
so the new server verifies and, if necessary, repairs the public ingress and
all four hostname associations without dashboard work. Older backups without
the editing token are supported; setup reuses its installed copy or requests it
separately.

For a bare-metal rebuild, clone and install the known-good Scriptorium version,
run `setup-server`, and provide the Stripe webhook secret and a Cloudflare
replica token if no migration bundle survived the wipe. A remotely managed
tunnel also needs a Cloudflare API token with Account / Cloudflare Tunnel /
Edit, Zone / Zone / Read, and Zone / DNS / Edit, supplied interactively, as
`CLOUDFLARE_API_TOKEN`, or with `--cloudflare-api-token-file`. Supply the separate
editing-domain DNS token at its prompt or with `--editing-api-token-file`.
No manual preparation of `~/website` or public-hostname dashboard routes is required;
Scriptorium obtains the site as payload and reconciles the tunnel ingress and
exact public DNS records itself.

## What It Installs

SimpleSuite programs:

- `simplebrowse`
- `simplewords`
- `simplesearch` — live phrase search inside `~/writing`, with highlighted excerpts; Enter opens SimpleWords at the selected match
- `simplenote` — blank-page notes, autosave, and a journal browser under `~/writing/notes`
- `simplefiles`
- `simplemail`
- `simplenet`
- `simplecal`
- `simpleclock`
- `simpleflac`
- `simplegame`
- `simplebook`
- `simplechange` — local document and ebook conversion with a batch queue and searchable format picker
- `simplepod`
- `simpleradio`
- `simplenews`
- `simplestats`
- `simplever`
- `simpleburn` — find an ISO with fzf, choose a drive in ncurses, confirm erasure, and write with dd; included on Linux, FreeBSD, and macOS
- `simplesave` — one date-named ZIP of writing, source, and intact Git repositories from writing, scriptorium, simplesuite, and optional website/simplewm in `~/backups`; excludes build output and caches
- `simplevis`
- `simplevol` (Linux volume/routing and FOSS audio effects)
- `simplebright` (`bright`) — brightness and night-warmth bars with runtime X11/Wayland/desktop capability detection

When selected on FreeBSD, Linux, or macOS, the installer also updates `simpleserve`
and requires the existing `simpleserved` system daemon.

Scriptorium also builds and installs two ncurses dashboards: `simplecheck` for
the `~/writing`, `~/scriptorium`, `~/simplesuite`, `~/website`, and `~/simplewm` Git
repositories, and `simpletrident` for verifying the installed Trident prongs
that apply to the machine's role.

Runtime and workflow tools installed by the package script include, depending
on platform availability:

- build tools, `pkg-config`, ncurses, GIO/GLib, libcurl, and OpenSSL headers
- `libnm >= 1.24` development files for the default SimpleNet Linux build
  (`libnm-dev` on Debian/Ubuntu)
- Python GI, GTK 3 introspection, and WebKit2GTK 4.1 for SimpleBrowse v4
  JavaScript mode on supported Linux and BSD families; macOS uses WKWebView
- `git`, `links`, `fzf`, `calcurse`
- GTK 3, VTE, PCRE2, FFmpeg, SDL 2, libass, FluidSynth, libsidplayfp and
  JSON-GLib for SimpleTerm and SimplePlay; Linux/BSD include a MIDI SoundFont
- Python 3.10+ with curses and FFmpeg with ffprobe and the LAME encoder for
  SimpleMP3 on Linux and macOS. Setup provisions yt-dlp and Deno in the user's
  cache as needed. Alpine and Void get Node.js from their package manager.
- `isync`/`mbsync` and `msmtp` for SimpleMail
- NetworkManager, iwd, or wpa_supplicant plus `iw`, `ip`, and `ping` for
  SimpleNet Wi-Fi management and adapter diagnostics
- `pdftotext`/poppler and `pandoc` for SimpleBook; its MOBI/Kindle converter
  `simplebook-mobi` builds with SimpleSuite from bundled libmobi sources,
  installs through the program manifest and is removed by uninstall/burn.
  No separate MOBI package or manual tool installation is needed.
- Python 3, Calibre, LibreOffice Writer/Calc, Pandoc, Poppler and DjVuLibre
  for SimpleChange. Its `simplechange-engine` helper, documentation and
  screenshots install with the app, including during a partial install.
  macOS uses the Calibre and LibreOffice Homebrew casks. No pip packages are
  needed; the helper carries the PDF rendering and memory settings.
- `zip`, `unzip`, `tar`, `file`, `less`, `curl`, `ca-certificates`, `rsync`
- `util-linux`, UDisks/GVfs, and native ext/FAT/exFAT/NTFS checkers for
  SimpleFiles drive discovery and mount recovery, plus cron tooling for
  SimpleCal reminder fallback
- in SimpleServe client mode, NFS client and Avahi discovery utilities for real
  filesystem mounts; server promotion adds NFS publishing, Samba, and the
  remaining dual-protocol server dependencies
- when selected, the official/native Tailscale package and persistent daemon
  for SimpleServe's encrypted remote transport on every Trident platform
- clipboard, desktop-open, trash, and audio helper packages where available

For a standalone SimpleNet build using wpa_supplicant, run the installer with
`SIMPLENET_WITH_NM=0` and launch `simplenet -b wpa`. This explicitly skips the
libnm build dependency; Linux builds otherwise require it.

Supported package targets are current Debian/Ubuntu, Arch-family distributions,
Fedora, Alpine (with `main` and `community`), Void, openSUSE Tumbleweed,
FreeBSD (`pkg`), and macOS/Homebrew. RHEL/CentOS-family releases, SLES, and openSUSE Leap do not
consistently carry the complete feature set in their default repositories; the
installer stops before changing packages unless the dependencies were already
provisioned. If platform detection is unknown, `scripts/install-packages.sh`
asks for a package family and stores the choice in
`~/.config/simplesuite/family`.

Use a currently supported distro release with its official repositories
enabled. In particular, full SimpleBrowse JavaScript mode needs WebKitGTK 4.1;
if an older release does not provide a required package, installation stops
with repository/release guidance instead of leaving a partially working build.

On Alpine stable, provision missing Calibre/libsidplayfp dependencies separately.
The pinned recipes in `packages/alpine-source/` are for an isolated builder;
Scriptorium never runs host `abuild` dependency transactions.
Scriptorium builds SimplePlay against the distribution's FFmpeg libraries.
Playback uses the formats available in those libraries. Missing optional
formats, such as game music handled by libgme, do not trigger an FFmpeg build.

Ubuntu 26.04 (Resolute) selects the retained GTK 3 Evince SDK
(`libevince-gtk3-dev`), which SimplePDF requires. Runtime versions are resolved
only if the guarded transaction leaves every installed package unchanged. Ubuntu 24.04 keeps its `libevince-dev` package selection.
Dependency diagnostics use the same release selection as package installation.
SimpleSuite rebuilds cached native programs and linked objects when the host
release, compiler, build flags or library SDK changes, even when source timestamps
survive an upgrade. The installer also refreshes SimpleMail's Python helper,
including during mail-only installs; it supports both legacy IMAP buffering and
Python 3.14's buffering used by Ubuntu 26.04.
Dependency audits and installed-file verification remain manual tools; the
normal installer does not run those audit phases or a test suite.
GdkPixbuf's development/runtime package is included for SimpleVis wallpaper
colors across desktop environments; this adds no installer audit phase.

On macOS 14.2 or newer, the same `./install.sh` path validates the selected SDK
and checks for the required Homebrew packages before starting SimpleSuite's
native Darwin build. It lists missing packages for the owner to provision. SimpleBrowse
uses WKWebView, SimpleFiles uses Disk Arbitration and Finder-compatible Trash,
SimpleNet uses CoreWLAN, SimpleStats uses Mach and IOKit, SimpleVis uses a Core
Audio process tap, and reminders use per-user launchd agents. No WebKitGTK or
PulseAudio compatibility package is installed for those native features.

## SimpleWM Source Checkout

On SimpleOS 0.8, `~/simplewm/config` is the live configuration.
`~/.config/simplewm` is a link to the same directory, and Super+Shift+R reloads it.
The installer uses `simplewm-setup` when available; the ISO also bundles Git
history so Calamares can create the checkout without internet access.


On a machine with SimpleWM installed, Scriptorium creates the optional
`~/simplewm` Git checkout from the installed revision and source snapshot.
SimpleCheck can commit/push/pull that writable source, and SimpleSave includes
it and its Git history. Existing checkout changes are preserved on reruns.
The installed program and system source snapshot remain in `/usr/local`;
edits in the working checkout take effect after a build and system install.
Personal session settings remain in `~/.config/simplewm`.

To recover a missing checkout separately, run:

```sh
python3 ~/scriptorium/scripts/ensure-simplewm-source.py
```

## SimpleSuite Checkout

SimpleSuite is cloned to:

```text
~/simplesuite
```

Override this with:

```sh
SIMPLESUITE_DIR=/path/to/simplesuite ./install.sh
SIMPLESUITE_REPO_URL=https://example/repo.git ./install.sh
```

On startup, the installer fetches its own tracked upstream and fast-forwards
the Scriptorium checkout. If its instructions changed, it restarts the updated
installer before selecting packages or installing programs. Local changes are
preserved; an update that needs to modify a dirty checkout stops with an error.
Source archives continue to work without a Git self-update.

The SimpleSuite checkout is then fetched and fast-forwarded separately.
A failed fetch stops installation instead of silently installing old source.
For a deliberate offline installation using both cached checkouts, run
`SCRIPTORIUM_OFFLINE=1 ./install.sh`; this does not claim to refresh upstream.
Scriptorium resolves the SimpleSuite checkout to an exact commit,
requires a clean tree, and refuses installation unless that commit passes the
SimpleWords release gate. It verifies the installed `simplewords --version`
and `/usr/local/share/simplesuite/install-manifest` against the resolved commit,
so a captured image retains its source provenance. The SimpleSuite build keeps
compiled programs in `~/simplesuite/build`, and Scriptorium atomically copies
those outputs into `/usr/local/bin` (override with `SIMPLESUITE_SYSTEM_BIN_DIR`).
It removes older copies of those commands from `~/.local/bin`, preserves
unrelated user commands, and keeps the existing SimpleOS daemon at
`/usr/local/sbin/simpleserved`. Helper scripts such as `simplesuite-uninstall`
and `setup-server` are also installed in the system bin directory. SimpleCheck and SimpleTrident
use that same directory and remove their legacy user-local copies after a
successful install. Both dashboards are rebuilt on each install; the presence
or timestamp of an old executable is not proof that it is current. To audit an
installation, run `scripts/verify-installed-programs.sh`. It compares installed
programs with their current build outputs, including the desktop programs and
audio engine, and checks the installed revision records.
`~/.local/bin` remains available for personal utilities.

On SimpleOS, development builds must also replace the corresponding commands
in `/usr/local/bin`. Standalone SimpleSuite's `make install` uses the same
default, with shared assets in `/usr/local/share/simplesuite`.
Keep `simplebrowse` and `simplebrowse-webkitd` together when installing browser
changes. Build outputs in `~/simplesuite/build` are build artifacts, not another
directory to add to PATH.

Shared audio assets are installed under:

```text
/usr/local/share/simplesuite/simplecal-alarm.mp3
/usr/local/share/simplesuite/simplewords-typewriter.wav
/usr/local/share/simplesuite/simplewords-typewriter-alt.wav
/usr/local/share/simplesuite/simplewords-typewriter-space.wav
/usr/local/share/simplesuite/simplewords-typewriter-enter.wav
/usr/local/share/simplesuite/simplewords-typewriter-delete.wav
```

The same directory also carries the sound-provenance notice and the internal
source-checkout record used by destructive uninstallation.

On Ubuntu, installing or updating SimpleServe installs the matching system daemon
and checks that systemd is running it. SimpleServe sets `x-gvfs-hide` and
`x-gvfs-notrash` on its NFS mounts so GNOME can save to local folders even when
a share goes offline. The installer also applies these hints to active
remembered mounts whose recorded source matches the live mount, without
disconnecting open files. If an active mount is unavailable during the update,
SimpleServe applies the hints when that share reconnects.

On other platforms, Scriptorium preserves an existing daemon by default.
A fresh machine receives the service for the chosen client/server role.
Set `SIMPLESUITE_INSTALL_SIMPLESERVE_SYSTEM=preserve` to keep an installed
daemon, or `skip` to omit service installation.

On Linux, SimpleServe records shared local drives by UUID in a marked managed
block in `/etc/fstab`, using `nofail` so an unplugged disk cannot block boot.
Unsharing a drive removes its entry, and both normal and purge uninstall remove
the entire managed block while preserving unrelated fstab mounts. SimpleServe
keeps Linux SMB shares in `/etc/samba/simpleserve.conf`; uninstall removes that
generated file and its marked `smb.conf` include while preserving unrelated
Samba settings and shares.

SimpleWords typewriter audio is native and needs no additional player or audio
development package. Its config is created at
`~/.config/simplewords/config` only when missing. The feature remains off by
default; volume `70` is recommended when it is enabled. Existing SimpleWords
config is never overwritten.

## Managed Dotfiles

Scriptorium currently links these paths into the checkout:

- `~/.config/calcurse/` -> `dotfiles/calcurse/`
- `~/.links/` -> `dotfiles/links/`
- `~/.config/simplecal/` -> `dotfiles/simplecal/`
- `~/.config/simplefiles/config` -> `dotfiles/simplefiles/config`
- `~/.config/simplenews/config` -> `dotfiles/simplenews/config`
- `~/.config/simplenews/urls` -> `dotfiles/simplenews/urls`

The SimpleCal dotfile directory includes both configuration and local calendar
data:

```text
dotfiles/simplecal/config
dotfiles/simplecal/data/events/
dotfiles/simplecal/data/reminders.db
```

Scriptorium writes the current SimpleCal config with `data_dir=data`, plus
defaults for reminder lead times, theme, today color, first day of week, clock
format, reminder auto-install state, and legacy migration state. Older
installations may still contain a legacy `DATA_DIR` line; SimpleCal accepts it,
but the lower-case `data_dir` key is the current form.

Most other SimpleSuite applications either use default local state paths or
create their own config files on first run. SimpleSuite's installer creates a
missing SimpleWords config without making it a Scriptorium-managed symlink.
Scriptorium only links files that exist in this repo. SimpleBrowse has no
Scriptorium-managed default config; it creates
`~/.config/simplebrowse/bookmarks` only when bookmarks are used.
SimpleBrowse v4 also installs and verifies the `simplebrowse-webkitd` and
`simplebrowse-jsdump` helpers. On supported Linux systems these enable `--js`,
the `B` (or legacy `J`) reload key, JavaScript dumps, and form replay through
WebKitGTK.

The managed SimpleFiles config follows the current startup behavior:
SimpleFiles opens in the invoking shell's current directory, or in a directory
passed as its command-line argument. The removed `START_DIR` config key is not
written by Scriptorium.

The managed SimpleNews URL file is preloaded with categorized technology,
poetry, literature, spirituality, education, classics/language, and podcast
feeds. Editing the linked file edits the copy tracked inside Scriptorium.

## Included Radio Playlists

The `playlists/` directory contains ready-to-use M3U station collections for
classical, grunge, house, jazz, lo-fi, relaxation, and techno. They remain in
the checkout rather than being copied elsewhere. Browse all of them with:

```sh
simpleradio ~/scriptorium/playlists
```

## Generated Files and System Adjustments

The installer may create or modify:

- `~/.bashrc`
- `~/.zshrc` when zsh is the login shell
- `~/.gitconfig`
- `~/.git-credentials`
- `~/.config/scriptorium/github-credential-user` when a PAT is stored
- `~/.config/simplemail/config`
- `~/.config/simplewords/config` when it does not already exist
- `/usr/local/share/simplesuite/` for alarm/typewriter assets and install metadata
- `~/.mbsyncrc`
- `~/.msmtprc`
- `~/.config/isyncrc`
- `~/.config/systemd/user/simplecal-reminders.service`
- the user's crontab, if systemd user services are unavailable
- `~/Downloads`, `~/Music`, and `~/Podcasts`

Dependency installation never upgrades, downgrades or removes an installed
package. APT transactions are simulated and checked again before unpacking.
Fonts, Fontconfig, FreeType, themes, graphics drivers, kernel and firmware are
protected. Package sources and AppArmor profiles are never rewritten. Missing
Tailscale/cloudflared packages must be available from owner-configured sources.
Other package managers refuse automatic missing-dependency installation until an
equivalent commit-time guard is verified. See [the complete installation audit](INSTALLER-AUDIT.md)
for all retained service, application-registration and user-configuration changes.

`~/.bashrc` receives `~/.local/bin` on PATH and these aliases. SimpleSuite
applications, including the SimpleCheck and SimpleTrident dashboards, are
installed in `/usr/local/bin`. On every repeated install Scriptorium
fast-forwards the SimpleSuite checkout, rebuilds the complete platform program
set, stages executable payload privately, atomically replaces the system
commands, preserves `simpleserved`, removes its own legacy short-command
symlinks from both bin directories, and reconciles shell aliases for installed
programs. Every short name becomes available after starting a new shell or sourcing
`~/.bashrc`. Platform- or role-specific aliases exist only
when their target is installed, and installers preserve unrelated commands.
Run `mp3` to open SimpleMP3. Scriptorium prepares its downloader and JavaScript
runtime during installation. Offline installations reuse installed or cached
components and leave any missing downloader components for the first online
launch.
On Linux, `simpleblue` and its shell alias `blue` are available without forcing the
optional BlueZ system stack onto machines whose owners do not want Bluetooth;
`simpleblue --setup-help` shows the opt-in setup for each supported platform.
If a Linux software radio block hides the controller, `blue` opens with
Bluetooth off. Press `p` to unblock Bluetooth, wait for the controller to
return, and scan. This recovery is built into Simpleblue and delivered by the
same Scriptorium installer and alias; it needs no startup service or additional
package. Opening `blue` leaves disabled radios off, and recovery leaves Wi-Fi
alone. Hardware blocks and missing permission to `/dev/rfkill` receive specific
instructions in the panel.
Rejected saved pairing keys are shown as `re-pair needed`, with instructions to
forget that pairing using `x` and `y`, put the device in pairing mode, and select
it and press Enter to pair again. The existing confirmation protects other
saved pairings.
The isolated integration check is
`python3 tests/simpleblue-recovery-check.py ../simplesuite`; it builds the real
program through Scriptorium, verifies the `blue` alias, and exercises blocked
startup, rejected keys, cancellation, and confirmed re-pairing against a
simulated radio without touching host radios.
SimpleOS images may include BlueZ as an explicit distribution feature. When
zsh or Fish is the login shell, the installer writes the same
shell setup to `~/.zshrc` or `~/.config/fish/conf.d/scriptorium.fish`, using the
shell's native PATH setup:

```sh
alias words='simplewords'
alias note='simplenote'
alias blue='simpleblue'
alias bright='simplebright'
alias files='simplefiles'
alias browse='simplebrowse'
alias burn='simpleburn'
alias flac='simpleflac'
alias mp3='simplemp3'
alias radio='simpleradio'
alias pod='simplepod'
alias vis='simplevis'
alias vol='simplevol'
alias clock='simpleclock'
alias check='simplecheck'
alias trident='simpletrident'
alias cal='simplecal'
alias stats='simplestats'
alias ver='simplever'
alias save='simplesave'
alias search='simplesearch'
alias game='simplegame'
alias book='simplebook'
alias astro='simpleastro'
alias translate='simpletranslate'
alias change='simplechange'
alias news='simplenews'
alias mail='simplemail'
alias net='simplenet'
alias serve='simpleserve'
alias suite-uninstall='simplesuite-uninstall'
```

## SimpleTrident

Run `simpletrident` or its `trident` alias after installing or repairing a
Trident machine. Its role-aware ncurses dashboard verifies:

- **SimpleServe / intranet:** both binaries, the configured client/server role,
  the persistent service, the live daemon control socket, managed NFS mounts,
  and—on servers—active NFS/SMB publishing, phone-compatible Linux NFS export
  policy, and removable-drive reconciliation. A packaged SimpleSuite source
  snapshot supplies the system verifier when no working checkout is present.
- **Tailscale / encrypted extranet:** the client and persistent daemon, a live
  `100.64.0.0/10` tailnet address, SimpleServe's active NFS/SMB publishing
  bridge on servers, and a live NFS reachability probe for every remembered
  client mount's Tailscale fallback.
- **OpenSSH / client + daemon:** verifies that both the outbound `ssh` client
  and inbound `sshd` daemon binary are installed on client and server roles.
- **Caddy website / local web origin:** the website checkout, installed Caddy
  configuration, Caddy/store services, local HTTP health, private-edition
  blocking, fulfillment/recovery-mail configuration, store health, blog sync,
  and the Cloudflare tunnel service on a server. Missing recovery mail or
  another supporting-service failure is `PARTIAL` when the local origin still
  works. The installed Caddy configuration is authoritative at runtime; a
  missing Scriptorium source snapshot only skips the optional provenance
  comparison and does not downgrade an otherwise healthy site. Packaged source
  snapshots are used as a fallback when available. This server-only prong is
  omitted entirely in client mode, so clients neither run nor recommend Caddy
  repair. The public Internet route remains outside this bounded local check.

Use Up/Down to select a category and Enter or `D` to open its evidence. A
failed category also shows repair commands and service-log commands. Press `R`
to rerun all checks and `Q` to quit. For scripts or remote troubleshooting,
`simpletrident --check` prints the same `OK`, `PARTIAL`, `DOWN`, or `UNKNOWN`
results and exits nonzero unless every category applicable to the detected
role is `OK`.

## SimpleCheck

Run `simplecheck` or its `check` alias to review branch, ahead/behind, and
working-tree status for `~/writing`, `~/scriptorium`, `~/simplesuite`,
`~/website`, and `~/simplewm` in one screen. Each file list is restricted
to its displayed folder.
Startup and normal refreshes are local; network access occurs only for an
explicit check, pull, or push. Local status and working-tree identification
run concurrently with bounded timeouts.

- `R`: refresh local status.
- `C`: fetch and prune each repository's remote-tracking refs, then recalculate
  ahead/behind counts. Fetches for distinct working trees run concurrently, so one slow remote
  does not make the other repositories wait in series.
- `L`: check remotes, then concurrently rebase repositories that are behind
  onto their freshly fetched upstreams using autostash.
- `P`: check remotes and refuse to continue if any repository is behind. If a
  working tree is dirty, SimpleCheck asks once for a commit message, runs
  `git add -A`, commits each dirty repository with that message, and pushes all
  available repositories concurrently. Missing directories are skipped.
- Up/Down or `j`/`k`: scroll; `Q`: quit. During a Git command, `Q`, Esc, or
  Ctrl-C cancels it with a 25 ms input polling ceiling. Local status snapshots
  have a 10-second timeout; network and mutating Git commands have a 45-second
  timeout.
- In the commit-message prompt, Left/Right and Home/End move the cursor;
  Backspace and Delete edit on either side of it.

Review every displayed change before pressing `P`: `git add -A` includes
tracked changes, deletions, and untracked files. Completion messages disappear
automatically, so the next command takes effect immediately.

## Mail and Credentials

Scriptorium configures Git with:

```text
credential.helper=store
pull.rebase=true
rebase.autoStash=true
```

During install it offers to store a GitHub username and personal access token.
Leave the username blank to skip authentication; public clones still work.
When provided, the token is checked against GitHub when the API is reachable
and stored by Git's credential store in `~/.git-credentials` with mode `600`.

If you choose Gmail setup, `scripts/setup-simplemail-gmail.sh` writes Gmail
IMAP/SMTP settings for `mbsync` and `msmtp`, creates local Maildir folders under
`~/.local/share/simplemail/mail`, and writes:

```text
~/.mbsyncrc
~/.msmtprc
~/.config/simplemail/config
```

The Gmail app password is stored in those local mail config files. The files
are chmodded to `600`, but they are still plaintext local secrets.

For local delivery that permanently removes each saved server copy, run
`scripts/setup-simplemail-gmail.sh --local-only` after installing the current
SimpleSuite. This configures `simplemail-fetch` with a persistent connection
and live Inbox notifications while SimpleMail is open. New mail appears as
soon as its local copy is saved, while server cleanup continues. Other folders
are checked every 10 seconds on the same connection; sending requests an
immediate check.
Complete MIME messages and attachments are saved durably before removal.
Existing local mail and folder choices are preserved; the remaining Gmail
archive, drafts, sent mail, spam and trash are also delivered locally.
The old `mbsync` channels are disabled in this mode to protect the local mail
from synchronization and keep it from being uploaded again. Sending still
uses Gmail SMTP through `msmtp`. Keep backups of the local Maildir, which
becomes the primary copy of your mail.
Rerunning Gmail setup preserves local delivery unless `--sync` explicitly
selects mirroring.

To disconnect the account from GitHub without deleting the four repositories
or their files, run:

```sh
./remove-github-connection.sh
```

This intentionally removes global and repository-local Git identity and
GitHub credential-helper settings, GitHub entries in common credential files
and supported keyrings, GitHub CLI authentication files, and GitHub SSH
`known_hosts` entries. Embedded credentials are stripped from GitHub remote
URLs while ordinary unauthenticated URLs are retained. Close the terminal
afterward to discard any GitHub token inherited by that shell.

## SimpleCal Reminders

After SimpleSuite is built, Scriptorium runs:

```sh
simplecal --install-reminders
```

SimpleCal prefers a persistent systemd user service:

```text
~/.config/systemd/user/simplecal-reminders.service
```

If systemd user services are unavailable, it falls back to a cron entry that
runs `simplecal --check-reminders` once per minute.

## Safety

See [INSTALLER-AUDIT.md](INSTALLER-AUDIT.md) for the package safety policy,
dependency review, validation and complete inventory of potentially intrusive operations.

Before linking dotfiles, existing targets are moved into:

```text
~/.scriptorium-backups/YYYYMMDD-HHMMSS-PID/
```

The main installer also prepares a temporary rollback copy of Git config,
SimpleSuite user files, linked dotfiles, mail config, SimpleCal config/state, and
user-installed dashboards. If installation fails, it asks whether to roll those
user files back. System binary replacements and package-manager changes are
not rolled back.
The installer does not repair APT sources or edit AppArmor profiles. The enabled SimpleServe system
service is preserved during installation and is outside the user-file rollback;
`simplesuite-uninstall` removes it and
its managed NFS/SMB configuration.

Tailscale package installation and tailnet enrollment are also outside the
user-file rollback. `burn.sh` deliberately does not log the machine out of
Tailscale, delete its node identity, or remove the package because other
services may rely on that connection. Use Tailscale's own logout/package
removal flow when that destructive action is actually intended.

This repo includes destructive cleanup scripts:

- `burn-writing.sh` removes the writing checkout and related writing
  credentials after confirmation.
- `burn.sh` invokes SimpleSuite's native burn, then removes any remaining
  Scriptorium-managed binaries, configs, typewriter/alarm assets, SimpleCal
  reminder services, SimpleMail setup, the privileged FreeBSD SimpleFiles
  helper, the SimpleServe system service and state, rollback backups, and both
  source checkouts after confirmation.

The single `BURN` confirmation authorizes both cleanup layers; there is no
second SimpleSuite prompt.

SimpleNote is included in binary, short-command symlink, and shell alias
cleanup. Normal SimpleSuite uninstall and `--purge` preserve `~/writing/notes`;
confirmed native `--burn` removes the notes directory, and Scriptorium's
`burn.sh` removes the entire writing checkout.

Do not run either script unless you intend that cleanup.

Scriptorium installs the OpenSSH programs but does not manage SSH keys,
`sshd_config`, or writing project contents during normal installation. It can
store GitHub and Gmail credentials locally if you choose those setup paths.
The managed SimpleCal dotfiles may include local calendar/reminder data, so
treat this checkout as private unless that data has been removed.

SimpleBook is the terminal PDF/EPUB/Kindle reader (`simplebook`); SimplePDF is the native
GTK PDF reader (`pdf`). Full installation invokes SimpleSuite's
`install-simplepdf.sh` alongside the Simpleterm and Simpleplay installers on
Linux/FreeBSD. You can run that script separately for installation or removal.
The package phase installs Evince's development files and verifies both
`evince-view-3.0` and `evince-document-3.0` before building SimplePDF. On
SimpleOS/Debian/Ubuntu this includes `libevince-dev` (`libevince-gtk3-dev` on
Ubuntu 26.04) and `poppler-data`.
