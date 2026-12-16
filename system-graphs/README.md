# System Graphs panel widget (KDE Plasma 6)

Shows CPU, RAM, temperature and network rates in the panel, each with its own colour, and the last 10
minutes of all four as graphs in a popup. It looks like the System Monitor's text-only face with a colour
swatch and the value for each, but it needs no sensor setup: it reads fixed sensors.

- **Panel**: CPU usage, RAM used, CPU temperature (left out when the machine reports none), and download
  over upload (stacked on two small rows, sharing one swatch). In a vertical panel the entries are stacked;
  in a narrow one the network rates can be cut off.
- **Hover or click** for the graphs: CPU, RAM, temperature and network (download and upload together) over
  the last 10 minutes, each with its latest reading and peak. Point at any graph to mark the same moment in
  all four and see the readings from then. Hovering never takes the keyboard from what you're typing;
  clicking keeps the graphs open until you click elsewhere.
- The last 10 minutes are kept in memory only, from the moment the widget loads, and are not written
  anywhere. The graphs are not repainted while they are closed.
- Sensors used: `cpu/all/usage`, `memory/physical/used` (and `/total`), `cpu/all/averageTemperature`,
  `network/all/download`, `network/all/upload`, read once a second.

## Install, update, remove

Install and update with `./install.sh system-graphs` (see the top-level README). After an update, restart
the shell, because Plasma keeps the old QML until it restarts:

```sh
systemctl --user restart plasma-plasmashell
kpackagetool6 -t Plasma/Applet -r local.system.graphs          # remove
```

Add it to a panel: right-click the panel, Add or Manage Widgets, search "System Graphs".

Plasma 6.6 only builds a widget's panel view when the widget also has a popup view (`fullRepresentation`),
which here is the graphs.
