# Docker Containers panel widget (KDE Plasma 6)

Shows a blue swatch and the number of running containers in the panel, styled like the System Monitor's
text-only face. With nothing running it is zero wide, so the panel shows no trace of it.

- **Hover** or **click** for the running containers, grouped by Compose project, with their status and
  memory, and the total memory they use.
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
