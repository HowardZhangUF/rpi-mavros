# Installing ROS 2 Jazzy + MAVROS on Raspberry Pi OS (Debian Bookworm) — Native, No Docker

A field-tested guide for getting ROS 2 Jazzy and MAVROS running natively on a Raspberry Pi 4B, based on an actual end-to-end build session including every error hit along the way.

**Hardware/OS assumptions:** Raspberry Pi 4B, Raspberry Pi OS 64-bit (Bookworm / Debian 12), `aarch64` architecture. 4GB RAM works but is tight — 8GB is more comfortable.

---

## Why Bookworm, and why this approach

ROS 2 has no official Raspberry Pi OS support — only Ubuntu. The community-maintained [Ar-Ray-code rpi-bullseye-ros2](https://github.com/Ar-Ray-code/rpi-bullseye-ros2) project publishes prebuilt `.deb` bundles that work specifically against **Bookworm's** package set (Python 3.11, matching Qt/SIP versions, etc.). Newer Raspberry Pi OS releases (Trixie/Debian 13) have moved to Python 3.13 and renamed packages, which breaks this bundle's dependency resolution — so this guide assumes you're specifically on Bookworm.

MAVROS itself isn't part of that desktop bundle and has no apt package on Debian at all, so it's built from source on top of the base ROS 2 install.

---

## Step 1 — Confirm you're actually on Bookworm

```bash
cat /etc/os-release
python3 --version
```
You want `VERSION_CODENAME=bookworm` and Python `3.11.x`. If you see Trixie/Python 3.13 instead, either reflash to Bookworm or expect to need a different (Trixie-targeted) ROS build source — the steps below are Bookworm-specific.

---

## Step 2 — Increase swap (do this before anything else)

The RPi 4B's RAM is not enough on its own to compile some of the larger ROS 2 / MAVROS packages, especially `mavros_uas.cpp` (heavy Eigen + GeographicLib + tf2 template instantiation). Skipping this step causes the Pi to grind to a near-halt from memory thrashing partway through a build.

```bash
sudo dphys-swapfile swapoff
sudo sed -i 's/CONF_SWAPSIZE=.*/CONF_SWAPSIZE=4096/' /etc/dphys-swapfile
sudo dphys-swapfile setup
sudo dphys-swapfile swapon
swapon --show
```
Confirm the output shows the full 4.0G before continuing.

> ⚠️ **This does not survive a reflash.** If you ever reinstall the OS, redo this step before building anything.

---

## Step 3 — Install ROS 2 Jazzy Desktop

```bash
cd ~
wget https://github.com/Ar-Ray-code/rpi-bullseye-ros2/releases/download/ros2-0.3.2/ros-jazzy-desktop-0.3.2_20240525_arm64.deb
sudo apt install ./ros-jazzy-desktop-0.3.2_20240525_arm64.deb
pip install --break-system-packages empy==3.3.4
sudo pip install --break-system-packages vcstool colcon-common-extensions
```

Check the [releases page](https://github.com/Ar-Ray-code/rpi-bullseye-ros2/releases) for a newer `.deb` version before running this — package versions and dates change over time.

**Verify:**
```bash
source /opt/ros/jazzy/setup.bash
ros2 topic list
```
You should see `/parameter_events` and `/rosout` with no errors. (Note: `ros2 --version` isn't a supported flag on this build's CLI — that's expected, not a bug.)

---

## Step 4 — Install Debian-native replacements for ROS tooling

Some standard ROS package names don't exist in plain Debian's apt archives — pip is the reliable path:

```bash
sudo pip install --break-system-packages vcstool rosinstall-generator rosdep
sudo rosdep init      # skip if already done
rosdep update
```

---

## Step 5 — Pull MAVROS and its dependencies as source

MAVROS has no apt package on this platform, and several of its dependencies (`geographic_msgs`, `diagnostic_updater`, `tf2`, `tf2_ros`) either don't exist as apt packages here either, or exist under **conflicting Debian package names left over from ROS 1** (see the pitfalls section below). The reliable fix is to pull everything as source into one workspace and let colcon build it together.

```bash
mkdir -p ~/mavros_ws/src
cd ~/mavros_ws

rosinstall_generator --format repos mavlink | tee /tmp/mavlink.repos
rosinstall_generator --format repos --upstream mavros | tee -a /tmp/mavros.repos
vcs import src < /tmp/mavlink.repos
vcs import src < /tmp/mavros.repos

# Dependencies not available as apt packages on Debian:
rosinstall_generator --format repos geographic_msgs | tee /tmp/geo.repos
vcs import src < /tmp/geo.repos

rosinstall_generator --format repos diagnostic_updater | tee /tmp/diag.repos
vcs import src < /tmp/diag.repos

rosinstall_generator --format repos tf2 | tee /tmp/tf2.repos
vcs import src < /tmp/tf2.repos

rosinstall_generator --format repos tf2_ros | tee /tmp/tf2_ros.repos
vcs import src < /tmp/tf2_ros.repos
```

> **Note:** `geometry2` is a *metapackage* — pulling it alone gets you an empty placeholder, not the actual `tf2`/`tf2_ros` source. Pull `tf2` and `tf2_ros` explicitly by name, as above.

---

## Step 6 — Resolve remaining dependencies with rosdep

```bash
rosdep install --from-paths src --ignore-src -y
```

If this reports something like:
```
E: Unable to locate package ros-jazzy-<something>
```
that package isn't available as apt on this system — pull it as source the same way as Step 5:
```bash
rosinstall_generator --format repos <package-name> | tee /tmp/<package-name>.repos
vcs import src < /tmp/<package-name>.repos
rosdep install --from-paths src --ignore-src -y
```
Repeat until rosdep reports all dependencies satisfied with no errors.

---

## Step 7 — Build (memory-safe settings)

```bash
cd ~/mavros_ws
source /opt/ros/jazzy/setup.bash
export MAKEFLAGS="-j1"
colcon build --symlink-install --executor sequential \
  --packages-up-to mavros \
  --cmake-args -DBUILD_TESTING=NO -DCMAKE_BUILD_TYPE=Release
```

**Why these flags matter on an RPi 4B:**
- `--executor sequential` — builds one package at a time instead of several in parallel, each competing for RAM.
- `MAKEFLAGS="-j1"` — one compile job at a time *within* a package too.
- `-DBUILD_TESTING=NO` — skips test targets, which pull in extra dependencies (e.g. `message_filters`) you don't need for a runtime install and cost real memory/time to compile.
- `-DCMAKE_BUILD_TYPE=Release` — drops debug symbol generation, cutting per-file memory use significantly versus the ROS 2 default `RelWithDebInfo`.

Expect this to take a long time — the `mavros` package alone took **~45 minutes** on an RPi 4B in this session. Large volumes of `-Wstringop-truncation` / `-Wmaybe-uninitialized` compiler warnings from mavros' own source are normal and harmless; they don't indicate a failed build.

**Source the new workspace when done:**
```bash
echo "source ~/mavros_ws/install/setup.bash" >> ~/.bashrc
source ~/.bashrc
ros2 pkg list | grep mavros
```

---

## Step 8 — Install the GeographicLib geoid datasets (required)

MAVROS will not start without this. The install script needs to run with real root privileges, **not** through `ros2 run` (which doesn't forward `sudo`):

```bash
find ~/mavros_ws/install -iname "install_geographiclib_datasets.sh"
sudo bash <path-from-above>
```

---

## Step 9 — Test it

```bash
ros2 run mavros mavros_node --ros-args -p fcu_url:=/dev/ttyACM0:57600
```
Swap in your actual flight controller connection (serial device path and baud rate, or a URL like `udp://:14550@` for a UDP telemetry link). Use `ros2 launch mavros px4.launch` or `apm.launch` depending on your autopilot.

---

## Troubleshooting reference — errors actually hit in this build, and why

| Symptom | Root cause | Fix |
|---|---|---|
| `Depends: python3-sip but it is not installable` | Installing a Bookworm-built `.deb` on a **Trixie** system — different Python/library versions | Confirm your actual OS with `cat /etc/os-release`; use the matching `.deb`/repo for your real Debian version |
| `E: Unable to locate package ros-jazzy-X` during `rosdep install` | The Ar-Ray-code install is one bundled `.deb`, not a live apt repo — anything not baked into that bundle simply isn't apt-installable | Pull the package as source with `rosinstall_generator` + `vcs import`, then rerun rosdep (it skips deps already present as source) |
| `target ... diagnostic_updater::diagnostic_updater ... not found` even after adding source | **ROS 1/ROS 2 package name collision.** Debian's generic archives ship legacy ROS 1 libraries under names that coincidentally match what rosdep looks for (e.g. `libdiagnostic-updater-dev`), so rosdep grabs the wrong lineage entirely | Pull the correct ROS 2 (ament) version as source into the workspace so it takes priority over the mismatched apt package |
| Same CMake "target not found" error **repeats identically** after the real fix is in place | **Stale CMake cache.** A package's `build/` directory was first configured before its dependency existed in the workspace; CMake caches that "not found" result and won't re-search on a normal rebuild | `rm -rf build/<pkg> install/<pkg>` then rebuild that package specifically. While iterating on dependencies, add `--cmake-clean-cache` to force fresh `find_package()` calls every build |
| `fatal error: tf2_ros/buffer.hpp: No such file` / similar header-not-found errors | The apt/bundled version of a package predates ROS 2's `.h` → `.hpp` header migration that Jazzy expects | Same fix as above — pull the current ROS 2 source, don't rely on the bundled/apt version |
| Pulling a stack (e.g. `geometry2`) doesn't actually provide the headers you need | Some ROS "stack" names are **metapackages** — placeholders listing dependencies, with no source code of their own | Pull the specific sub-package (`tf2`, `tf2_ros`, etc.) by its real name, not the umbrella name |
| Build grinds to a near-halt / SSH becomes unresponsive partway through a large file | RAM exhaustion → heavy swap thrashing (or an OOM-killed compiler process) | Increase swap (Step 2), rebuild with `-j1` and `-DCMAKE_BUILD_TYPE=Release` (Step 7). Check `free -h` and `dmesg \| grep -i oom` to confirm |
| `This script requires root privileges!` running `ros2 run mavros install_geographiclib_datasets.sh` | `ros2 run` doesn't forward `sudo` | Locate the script under `install/mavros/...` and run it directly with `sudo bash <path>` |

---

## Key lessons for next time

1. **Always confirm your actual OS codename and Python version first** — a mismatch between what you *think* you're running and what's actually installed (e.g. after a reflash) was the root cause of several failures in this session.
2. **The Ar-Ray-code `.deb` is a static bundle, not a live apt repository.** Anything outside it needs to be source-built.
3. **Debian's generic package archive can silently shadow ROS 2 packages with same-named ROS 1 libraries.** If a CMake target can't be found despite the dependency seeming "installed," check whether apt actually gave you the ROS 1 version.
4. **When adding a new dependency mid-build, wipe that package's (and dependents') build cache**, or use `--cmake-clean-cache` — otherwise CMake happily keeps using stale, wrong answers.
5. **Budget real time and swap for this on an RPi 4B.** A single heavy package can take the better part of an hour; without enough swap, it can hang the whole machine instead of just being slow.

---

## Appendix — Publishing Your Own Prebuilt Package

Once your build works, you can share it so other people don't have to repeat this whole process. Two approaches, in order of effort.

### Option A — Single `.deb` on a GitHub Release (matches the Ar-Ray-code pattern)

This is a static file people `wget` and `apt install ./file.deb` — no live apt repository, but fast to set up and matches what the community already expects from this style of project.

**1. Install the packaging tool**
```bash
sudo apt install -y ruby ruby-dev build-essential
sudo gem install --no-document fpm
```

**2. Decide on an install layout**
Don't try to merge your build into `/opt/ros/jazzy` itself — keep it as a separate **overlay** that depends on the Ar-Ray-code base install already being present. This mirrors how ROS workspaces normally layer on top of a base install via `setup.bash` chaining, and avoids file-ownership conflicts with the base package.

**3. Build the `.deb`**
```bash
fpm -s dir -t deb \
  -n ros-jazzy-mavros-bundle \
  -v 1.0.0 \
  -a arm64 \
  --description "ROS 2 Jazzy + MAVROS prebuilt for Raspberry Pi OS Bookworm (RPi4)" \
  --maintainer "Your Name <you@example.com>" \
  --depends "ros-jazzy-desktop" \
  --after-install after_install.sh \
  ~/mavros_ws/install/=/opt/ros/jazzy_mavros_overlay/
```
`--after-install` is optional but a nice touch — a small script that appends the overlay's `source` line to `/etc/profile.d/` so users don't have to do it manually:
```bash
# after_install.sh
#!/bin/bash
echo "source /opt/ros/jazzy_mavros_overlay/setup.bash" > /etc/profile.d/ros-mavros-overlay.sh
chmod +x /etc/profile.d/ros-mavros-overlay.sh
```

**4. Sanity-check the package before publishing**
```bash
dpkg -c ros-jazzy-mavros-bundle_1.0.0_arm64.deb   # lists file contents — check paths look right
sudo dpkg -i ros-jazzy-mavros-bundle_1.0.0_arm64.deb   # test install locally
source /opt/ros/jazzy_mavros_overlay/setup.bash
ros2 pkg list | grep mavros   # confirm it actually works after install
```
Ideally test this on a **second, clean** Raspberry Pi OS Bookworm system before publishing — a package that "works" only on the machine it was built on (due to leftover absolute paths, missing runtime deps, etc.) is a common trap.

**5. Create the GitHub repo**
```bash
mkdir rpi-bookworm-mavros && cd rpi-bookworm-mavros
git init
# add a README modeled on the Ar-Ray-code style (wget + apt install ./file.deb instructions)
git add README.md
git commit -m "Initial README"
git branch -M main
git remote add origin https://github.com/<you>/rpi-bookworm-mavros.git
git push -u origin main
```

**6. Publish the release**
Via the GitHub web UI: **Releases → Draft a new release**, tag it `v1.0.0`, and drag the `.deb` in as a binary asset.

Or via the [GitHub CLI](https://cli.github.com/):
```bash
gh release create v1.0.0 ros-jazzy-mavros-bundle_1.0.0_arm64.deb \
  --title "v1.0.0 — ROS 2 Jazzy + MAVROS for RPi4 Bookworm" \
  --notes "Prebuilt MAVROS overlay for ros-jazzy-desktop on Raspberry Pi OS Bookworm arm64."
```

**7. README instructions for your users** (same pattern as Ar-Ray-code's):
```bash
wget https://github.com/<you>/rpi-bookworm-mavros/releases/download/v1.0.0/ros-jazzy-mavros-bundle_1.0.0_arm64.deb
sudo apt install ./ros-jazzy-mavros-bundle_1.0.0_arm64.deb
```

**To ship an update later:** bump the version number, rebuild the `.deb`, and repeat steps 6–7 with a new tag. Users re-run the same `wget`/`apt install` pattern manually — there's no auto-update path with this approach, which is the main thing Option B buys you.

---

### Option B — A real signed apt repository (what `rospian-repo` does)

This gives users `apt update && apt install ros-jazzy-mavros` with proper versioning, at the cost of more setup. It's hosted for free on GitHub Pages.

**1. Install repo tooling**
```bash
sudo apt install -y reprepro gnupg dpkg-dev
```

**2. Generate a signing key** (non-interactive, no passphrase — fine for an automated publishing key; use a real passphrase if you'll sign manually each time)
```bash
gpg --batch --yes --passphrase '' --quick-generate-key \
  "Your Repo Name (bookworm) <you@example.com>" ed25519 default 0
gpg --list-secret-keys --with-fingerprint --keyid-format=long
```
Note the 40-character fingerprint printed — you'll need it next.

**3. Export the public key** (this is what users will import to trust your repo)
```bash
mkdir -p ~/aptrepo-publish
gpg --armor --export "you@example.com" > ~/aptrepo-publish/archive-keyring.asc
```

**4. Set up the reprepro repo structure**
```bash
mkdir -p ~/aptrepo/conf
cat > ~/aptrepo/conf/distributions <<'EOF'
Origin: rpi-bookworm-mavros
Label: rpi-bookworm-mavros
Suite: stable
Codename: bookworm
Architectures: arm64
Components: main
Description: ROS 2 Jazzy + MAVROS packages for Raspberry Pi OS Bookworm (arm64)
SignWith: <YOUR_40_CHAR_FINGERPRINT>
EOF
```

**5. Add your `.deb`(s) to the repo**
```bash
cd ~/aptrepo
reprepro includedeb bookworm ~/ros-jazzy-mavros-bundle_1.0.0_arm64.deb
```
You can add multiple packages this way — e.g. split `mavros`, `mavros_msgs`, and `mavros_extras` into separate `.deb`s if you want a more granular install experience like the official ROS repos offer, rather than one big bundle.

**6. Publish via GitHub Pages**
```bash
cd ~/aptrepo
git init
git checkout --orphan gh-pages
git add dists pool conf
cp ~/aptrepo-publish/archive-keyring.asc .
git add archive-keyring.asc
git commit -m "Publish apt repo"
git remote add origin https://github.com/<you>/rpi-bookworm-mavros.git
git push -u origin gh-pages
```
Then in the repo's **Settings → Pages**, set the source to the `gh-pages` branch (this is usually auto-detected once the branch exists).

**7. README instructions for your users:**
```bash
curl -fsSL https://<you>.github.io/rpi-bookworm-mavros/archive-keyring.asc | gpg --dearmor | sudo tee /usr/share/keyrings/rpi-bookworm-mavros-keyring.gpg >/dev/null
echo "deb [arch=arm64 signed-by=/usr/share/keyrings/rpi-bookworm-mavros-keyring.gpg] https://<you>.github.io/rpi-bookworm-mavros bookworm main" | sudo tee /etc/apt/sources.list.d/rpi-bookworm-mavros.list
sudo apt update
sudo apt install ros-jazzy-mavros-bundle
```

**8. Shipping updates:**
```bash
cd ~/aptrepo
reprepro includedeb bookworm ~/ros-jazzy-mavros-bundle_1.1.0_arm64.deb
reprepro export
git add dists pool
git commit -m "v1.1.0"
git push
```
Users just run `sudo apt update && sudo apt upgrade` — no manual re-download needed. This automatic-upgrade path is the real payoff for the extra setup versus Option A.

**A note on trust:** anyone adding your repo is trusting your signing key with root-level package installs on their system. Keep the private key secure, and consider documenting your build process publicly (like this guide) so people can verify what they're installing rather than trusting it blindly.