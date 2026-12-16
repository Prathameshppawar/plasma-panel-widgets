#!/usr/bin/env bash
# Install or upgrade the Plasma panel widgets in this repository.
# Usage: ./install.sh [claude-usage|docker-containers|system-graphs]
set -euo pipefail
cd "$(dirname "$0")"

ALL=(claude-usage docker-containers system-graphs)

if ! command -v kpackagetool6 >/dev/null 2>&1; then
  echo "kpackagetool6 not found: this needs KDE Plasma 6." >&2
  exit 1
fi

if [ "$#" -eq 0 ]; then
  names=("${ALL[@]}")
elif [ "$#" -eq 1 ]; then
  names=("$1")
else
  echo "Usage: ./install.sh [claude-usage|docker-containers|system-graphs]" >&2
  exit 1
fi

for name in "${names[@]}"; do
  case "$name" in
    claude-usage | docker-containers | system-graphs) ;;
    *)
      echo "Unknown widget '$name'. Use one of: ${ALL[*]}" >&2
      exit 1
      ;;
  esac
done

upgraded=0
for name in "${names[@]}"; do
  id=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["KPlugin"]["Id"])' "$name/package/metadata.json")
  status=0
  kpackagetool6 -t Plasma/Applet -s "$id" >/dev/null 2>&1 || status=$?
  if [ "$status" -eq 0 ]; then
    echo "Upgrading $name ($id)"
    kpackagetool6 -t Plasma/Applet -u "$name/package"
    upgraded=1
  elif [ "$status" -eq 3 ]; then
    echo "Installing $name ($id)"
    kpackagetool6 -t Plasma/Applet -i "$name/package"
  else
    echo "kpackagetool6 failed checking $id (exit $status)" >&2
    exit "$status"
  fi
done

echo
echo "To add a widget: right-click the panel > Add or Manage Widgets, then search for"
echo "\"Claude Usage\", \"Docker Containers\" or \"System Graphs\"."
if [ "$upgraded" -eq 1 ]; then
  echo
  echo "An existing widget was upgraded. It takes effect after:"
  echo "  systemctl --user restart plasma-plasmashell"
fi
