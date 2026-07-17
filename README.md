# rpi-mavros

> Prebuilt ROS 2 Jazzy + MAVROS `.deb` for Raspberry Pi OS Bookworm (RPi 4B, arm64) — no source build required.

Prebuilt **ROS 2 Jazzy MAVROS** overlay for **Raspberry Pi OS 64-bit (Bookworm / Debian 12)** on Raspberry Pi 4B (`arm64`).

Skip the ~1 hour source build — install MAVROS (+ `mavros_msgs`, `libmavconn`, `mavlink`, `geographic_msgs`, `diagnostic_updater`, `tf2`, `tf2_ros`) as a single `.deb` on top of the community [Ar-Ray-code ros-jazzy-desktop](https://github.com/Ar-Ray-code/rpi-bullseye-ros2) package.

## Requirements

- Raspberry Pi 4B (or newer), Raspberry Pi OS **64-bit Bookworm** (`VERSION_CODENAME=bookworm`, Python 3.11)
- [Ar-Ray-code `ros-jazzy-desktop`](https://github.com/Ar-Ray-code/rpi-bullseye-ros2/releases) already installed:

```bash
wget https://github.com/Ar-Ray-code/rpi-bullseye-ros2/releases/download/ros2-0.3.2/ros-jazzy-desktop-0.3.2_20240525_arm64.deb
sudo apt install ./ros-jazzy-desktop-0.3.2_20240525_arm64.deb
```

## Install

```bash
wget https://github.com/HowardZhangUF/rpi-mavros/releases/download/v1.0.0/ros-jazzy-mavros-bundle_1.0.0_arm64.deb
sudo apt install ./ros-jazzy-mavros-bundle_1.0.0_arm64.deb
```

The package installs to `/opt/ros/jazzy_mavros_overlay` and adds a `/etc/profile.d` entry so new login shells source it automatically. It also downloads the GeographicLib geoid datasets MAVROS requires (needs network access during install).

## Use

```bash
source /opt/ros/jazzy_mavros_overlay/setup.bash   # or just open a new login shell
ros2 run mavros mavros_node --ros-args -p fcu_url:=/dev/ttyACM0:57600
```

Swap in your own flight controller connection (serial device + baud, or e.g. `udp://:14550@`).

## Verify

```bash
source /opt/ros/jazzy_mavros_overlay/setup.bash
ros2 pkg list | grep mavros
```

## How it was built

Built natively on a Raspberry Pi 4B following the full source-build procedure documented in this repo's build guide: swap increased to 4GB, all MAVROS dependencies pulled as source with `rosinstall_generator` + `vcs import`, built with `colcon build --executor sequential` / `MAKEFLAGS=-j1` / `-DCMAKE_BUILD_TYPE=Release`, then packaged with [fpm](https://fpm.readthedocs.io/) as an overlay that layers on the Ar-Ray-code base install.
