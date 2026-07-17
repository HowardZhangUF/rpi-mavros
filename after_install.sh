#!/bin/bash
# Make the overlay auto-sourced for login shells
echo "source /opt/ros/jazzy_mavros_overlay/setup.bash" > /etc/profile.d/ros-mavros-overlay.sh
chmod +x /etc/profile.d/ros-mavros-overlay.sh

# MAVROS refuses to start without the GeographicLib geoid datasets.
# Install them now if missing (needs network; safe to re-run).
if [ ! -f /usr/share/GeographicLib/geoids/egm96-5.pgm ]; then
  GEO_SCRIPT=$(find /opt/ros/jazzy_mavros_overlay -iname "install_geographiclib_datasets.sh" | head -1)
  if [ -n "$GEO_SCRIPT" ]; then
    bash "$GEO_SCRIPT" || echo "WARNING: GeographicLib dataset download failed (no network?). Re-run: sudo bash $GEO_SCRIPT"
  fi
fi
exit 0
