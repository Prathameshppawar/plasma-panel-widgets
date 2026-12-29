# Docker Containers panel widget (KDE Plasma 6)

Shows a blue swatch and the number of running containers in the panel, styled like the System Monitor's
text-only face. With nothing running it is zero wide, so the panel shows no trace of it.

- **Hover** for a summary: each Compose project with its container count and memory, the total, and any
  container that is unhealthy, restarting or paused.
- **Click** for the full list: a search box (name, image or project) and the projects as groups you can
  open and close. Each container has a health dot (green healthy, grey no healthcheck, orange starting or
  restarting, red unhealthy, hollow paused), its uptime and its memory. It scrolls, and open groups and
  the scroll position stay put through the 15-second refresh.
- Checks every 15 seconds with `docker ps` (and `docker stats` only while something runs).
- Needs the `docker` CLI and permission to use it (your user in the `docker` group).

## Install, update, remove

Install and update with `./install.sh docker-containers` (see the top-level README). After an update,
restart the shell, because Plasma keeps the old QML until it restarts:

```sh
systemctl --user restart plasma-plasmashell
kpackagetool6 -t Plasma/Applet -r local.docker.running         # remove
```

Add it to a panel: right-click the panel, Add or Manage Widgets, search "Docker Containers". It is
invisible until a container runs, so place it while one is running, or in panel edit mode.
