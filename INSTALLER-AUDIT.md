# Installer host-safety audit

Audited 2026-12-04. Changes cover Scriptorium and the adjacent SimpleSuite
installers it invokes. No host installation, package rollback, repository edit,
service activation, font change or desktop-setting change was performed during
this audit. Validation used mocks and real APT/dpkg in disposable roots.

## Transaction policy

Scriptorium routes dependency installation through `scripts/install-missing-packages.sh`.
Standalone SimpleSuite has its own copy of the guard.

On Ubuntu/Debian it filters installed packages, checks for unfinished dpkg work,
and simulates the complete missing-package transaction. It refuses upgrades,
downgrades, reinstalls, configuration of existing packages, removals, protected
host components and unrecognized output. The complete solver diagnostic is shown.
There is no retry that relaxes policy, general upgrade, automatic repair,
automatic repository refresh, persistent package hold, or autoremove.

Execution selects the reviewed versions and architectures, with recommendations,
suggestions and automatic removal disabled. A protocol-3 APT hook revalidates the
actual transaction under APT's lock, before any existing debconf preconfiguration
hooks. It compares the package snapshot again before the first unpack, checks the
original installed versions, rejects
unreviewed actions, and inspects every archive and maintainer script before dpkg.
It refuses protected font/theme paths, known rendering/appearance commands and
payload files that would overwrite existing files. Existing administrator hooks
are preserved after this check. `NEEDRESTART_MODE=l` requests reporting rather
than unrelated automatic service restarts.

Missing protected graphics, kernel, firmware, font, Fontconfig, FreeType, theme,
core runtime or audio-server packages must be provisioned by the owner. Existing
packages are reused. On Ubuntu 24.04, the main installer first checks whether it
can build the suite using installed runtimes. It can extract matching SimplePlay
and SimplePDF development files into a temporary directory using cached archives
or downloads from the existing APT indexes. It reports missing feature tools
after installation. If the build prerequisites are unavailable, dependency
provisioning still goes through the guarded transaction.

For pacman, DNF/Yum, Zypper, APK, XBPS, FreeBSD pkg and Homebrew, this revision
queries installed packages and **refuses automatic installation when something
is missing**. A commit-time equivalent to the APT guard has not been verified for
those managers. It prints the missing list instead of risking transitive changes
or a partial Arch upgrade. Gentoo also refuses automatic installation. Builds and
application installation remain available with dependencies already provisioned.
This is a deliberate restriction of automatic dependency provisioning.

Native distribution maintainer scripts and administrator APT hooks are trusted
host code, not sandboxed programs. The guard checks the transaction, file payloads
and known intrusive commands; it is not an arbitrary-code sandbox for malicious
packages. Package installation still updates dpkg/APT records and can run normal
linker/MIME triggers and activate a newly installed requested service.

## Potentially intrusive operations discovered

| Location | Operation found | Disposition |
| --- | --- | --- |
| `install.sh` POSIX bootstrap | Direct APK/pkg Bash installation before the main dependency stage | Routed through the shared policy; unsupported safe bootstrap fails with instructions. |
| `scripts/install-packages.sh` | Whole dependency lists passed to APT; `--no-upgrade` did not constrain transitive upgrades | Installed packages filtered, full simulation and commit-time validation added. |
| Same; Tailscale and website setup | Direct DNF/Zypper/APK/XBPS/pkg/Homebrew transactions could change installed dependencies | All routed through the shared policy. |
| Same; Tailscale and website setup | `pacman -Syu`, database/keyring refreshes and keyring replacement | Removed. No full or partial system upgrade is attempted. |
| Package scripts | Automatic APT/APK/pkg/Zypper index refreshes and unconditional retry | Removed; existing administrator-selected metadata is used. Stale metadata produces a failure, not an automatic system repair. |
| `install.sh` | Rewriting `.list` and Deb822 `.sources` files to disable CD-ROM sources | Removed; repository selection belongs to the owner. |
| `install.sh` | Appending mbsync AppArmor rules, modifying a packaged profile and reloading it | Removed. Restrictive mail policy must be configured separately by the owner. |
| `scripts/install-packages.sh` | Preseeding msmtp debconf settings to disable its AppArmor choice | Removed. |
| Tailscale setup | Downloading/installing APT signing keys, source files and RPM repository definitions | Removed; only already configured sources are used. Existing connected Tailscale nodes retain their no-op path. |
| Website setup | Cloudflare APT key/source installation and unguarded package or downloaded-binary installation | Removed; cloudflared uses the shared policy and configured repositories. |
| Main package lists and standalone SimpleTerm/Play/PDF installers | Explicit DejaVu font, Fontconfig and Adwaita icon-theme installation | Removed. Existing fonts and themes are reused; transitive protected changes are refused. |
| `scripts/ubuntu-media-packages.sh` | Explicit FFmpeg SONAME runtime selection on Ubuntu 26.04 | Removed as redundant; the correct Evince SDK remains, and its runtime dependencies are checked by the guard. |
| Main package lists | Installing PipeWire/PulseAudio replacements, WirePlumber, and a JACK provider | Removed. Existing audio setup is preserved; effects plugins do not select an audio server. Missing effects backends remain an optional diagnostic. |
| Main package lists | Installing an editor and cron even when an existing editor/reminder backend suffices | Existing providers are reused. Redundant X11 clipboard alternatives were trimmed. |
| `scripts/install-alpine-source-deps.sh` and APKBUILD recipes | Root `abuild -Fr` can install/upgrade build dependencies and remove build-dependency sets after building | Automatic host builds disabled. Recipes remain available for a separate isolated builder. |
| `burn.sh` (additional cleanup audit) | `apt-get purge snapd`, `apt-get autoremove`, DNF removal and deleting `~/snap` based on an old installer marker | Removed. Shared OS packages and Snap data are preserved. |
| `scripts/install-simplesuite.sh` / SimpleSuite `build.sh` | Nested package bootstrapping during an application build | Nested package installation forced off by Scriptorium. Standalone SimpleSuite installers and macOS build bootstrap now use the same guard. |
| `scripts/checkdeps.sh` | Copy/paste guidance bypassed the dependency policy | Guidance now calls the guard. |
| Scriptorium refresh; SimpleSuite/website checkout setup; `ensure-simplewm-source.py` | Fetch/clone and fast-forward application source repositories; may create an editable source checkout | Retained application-source behavior. Website bootstrap also refreshes its checkout before its downstream verification phase. No OS repository or package transaction is involved. |
| Suite, SimpleCheck, SimpleTrident and desktop installers | Root copies/replacements of suite executables, assets and setup-server under `/usr/local`; removal of suite-owned legacy copies/aliases | Retained application installation. Ubuntu SimpleServe upgrades also install the matching service and update GNOME hints for remembered NFS mounts. Other platforms preserve an existing daemon by default. |
| SimpleTerm/Play/PDF installation | Desktop launchers, suite icon assets, compatibility entries under `/usr/share/applications`, desktop MIME database refresh; macOS `.app` and LaunchServices registration | Retained application registration. No theme selection, display-font installation, font-cache command, rendering setting, hinting, antialiasing or DPI change is added. |
| FreeBSD helper installation | Root-owned setuid SimpleFiles unmount helper (`root:operator`, mode 4550) | Retained required, narrowly scoped application helper. |
| Selected SimpleServe networking | `/etc/simpleserve-role`, root daemon/service files, enabling/starting/restarting the suite service; role-specific OpenRC/runit/rc.d/launchd integration | Retained for the chosen network role. `none` skips it. Existing daemon preservation remains. |
| SimpleServe daemon activated by network setup | Managed NFS exports, persistent mounts/fstab and Samba publication/configuration; discovery and network services | Retained networking feature, scoped by client/server role. These are OS configuration changes and should be selected only when the owner wants Trident networking. |
| Selected Tailscale setup | Enabling/starting the daemon, login/enrollment, persistent node identity and optional preference changes | Retained when selected; existing connected nodes are preserved. DNS acceptance defaults off. |
| Explicit `setup-server` promotion | Root Caddy configuration, service units/drop-ins/timers or platform equivalents, cloudflared token/config files, store environment/database imports and permissions | Retained explicitly invoked server feature; package installation is guarded. Server promotion is separate from ordinary application setup. |
| Same | Home traversal ACL for the caddy user and network/service activation | Retained server-hosting requirement. No desktop appearance changes. |
| Same, Cloudflare configuration helper | Remote tunnel ingress and DNS reconciliation using supplied API credentials | Retained explicitly selected hosting behavior; not performed during this audit. |
| Main installer, mail setup and dotfile linker | Global Git identity/credentials/helper settings; shell PATH/aliases; mail settings; backed-up symlinks replacing managed application configurations | Retained Scriptorium workflow. Existing rollback backs up user files only, not OS packages/services. App-specific SimpleCal colors are not GTK/Qt or desktop settings. |
| SimpleCal reminder installation | User systemd service/timer, launchd agent or user crontab entry | Retained requested application reminder backend. |
| SimpleMP3 preparation | Network downloads/updates of downloader and JavaScript runtime in the user's application cache | Retained application-local behavior; no OS package manager is called. |
| Main installer | Creating Downloads/Music/Podcasts and application config/state directories | Retained application/workflow data creation. |

## Development dependency review

The C/C++ programs require a compiler, libc headers and make. Packaging-oriented
`build-essential`/`base-devel`/`build-base` aggregates were replaced with explicit
compiler/make/header requirements, avoiding unrelated package-building tools.
GTK, VTE and PCRE2 headers are required by SimpleTerm; Evince view/document headers
by SimplePDF; FFmpeg, SDL2, Cairo, libass, FluidSynth, libsidplayfp and JSON-GLib
headers by SimplePlay. Ncurses, GLib/GIO/GdkPixbuf, curl/OpenSSL, libnm and the
selected Avahi/X11/XRandR/Wayland headers have direct build consumers in the suite.
They remain necessary when building those applications from source. Missing headers
that require upgrading installed runtimes now cause a refusal.

Scriptorium uses `--no-deps --system-ffmpeg` for SimplePlay. Private FFmpeg SDKs,
libgme/libopenmpt/dav1d development packages and nasm are therefore not added to
Scriptorium's dependency set. The standalone private-FFmpeg path retains its
separate, guarded dependencies. No WebKit development SDK, Python development
headers or global pip installation is required for the GI helper. Display fonts,
themes and broad Alpine packaging/build infrastructure are not application build
requirements. MIDI SoundFonts are instrument samples, not display fonts, and
remain application data for MIDI playback.

## Validation

- `python3 tests/package-safety-check.py`: safe missing-only execution, no-op with
  installed inputs, 26 refused simulated/commit-time scenarios, protected packages,
  preserved preconfiguration-hook ordering and refusal by other manager families.
- `python3 tests/package-safety-apt-check.py`: real APT/dpkg in disposable roots;
  safe SDK plus transitive runtime installed; empty indexes, installed-package upgrade conflict,
  font payload and font-cache maintainer script refused; existing package preserved.
- Desktop install phase, portability/daemon defaults, client/server role setup,
  shell syntax and whitespace checks.

No live installer, sudo deployment, package rollback or broad desktop/service test
was run. Other package managers were tested for refusal, not safe automatic installs.
