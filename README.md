# Plasma panel widgets

Three small KDE Plasma 6 panel widgets. Install the ones you want. Each one works only with your own machine and account.

![Panel](docs/panel.png)

Left to right: System Graphs, Docker Containers, Claude Usage.

| Widget | What it shows | Needs |
|---|---|---|
| Claude Usage | How much of your Claude plan is left. S = 5-hour session, W = weekly. A mark on each bar shows an even pace to the reset (weekends are left out of the weekly pace). Colour is the forecast (orange = on course to hit the limit). Hover for reset times and the forecast. Click to switch between % left and % used. | Claude Code signed in with a Claude subscription on this machine. |
| System Graphs | CPU, RAM, temperature (when the machine reports one) and network rates, each with its colour. Hover or click for graphs of the last 10 minutes; point at one to compare the same moment in all four. | Nothing extra: it uses the same sensors as the System Monitor. |
| Docker Containers | A blue swatch and the number of running containers, nothing when none run. Hover for a summary by Compose project; click for a list you can scroll and search, with health and memory per container. | The `docker` CLI and your user in the `docker` group. |

## Install

```sh
git clone https://github.com/Prathameshppawar/plasma-panel-widgets.git
cd plasma-panel-widgets
./install.sh                    # all three, or one: ./install.sh claude-usage / docker-containers / system-graphs
```

Then right-click the panel, choose Add or Manage Widgets, and search for "Claude Usage", "Docker Containers" or "System Graphs".

## Update

```sh
git pull && ./install.sh && systemctl --user restart plasma-plasmashell
```

## Remove

```sh
kpackagetool6 -t Plasma/Applet -r local.claude.usage
kpackagetool6 -t Plasma/Applet -r local.docker.running
kpackagetool6 -t Plasma/Applet -r local.system.graphs
```

## Before you install Claude Usage

- It reads the usage that Claude Code saves in `~/.claude.json`.
- When that is more than 5 minutes old, it checks Anthropic's usage endpoint (the one `/usage` uses), at most every 5 minutes.
- For that check it uses your Claude Code login token from `~/.claude/.credentials.json`. The token is sent only to api.anthropic.com. It is never stored or renewed.
- The endpoint is undocumented and could change.

Details are in [claude-usage/README.md](claude-usage/README.md).

## Requirements

KDE Plasma 6 (built on 6.6) and python3. Not for macOS or Windows.
