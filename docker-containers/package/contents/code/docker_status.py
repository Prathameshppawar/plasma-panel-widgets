#!/usr/bin/env python3
"""Print the running Docker containers as one line of JSON for the panel widget.

When Docker isn't installed, isn't running or can't be reached, it prints an empty list, and the
widget takes no space in the panel.
"""

import json
import re
import shutil
import subprocess

UNITS = {"B": 1, "KIB": 1024, "MIB": 1024**2, "GIB": 1024**3, "TIB": 1024**4, "KB": 1000, "MB": 1000**2, "GB": 1000**3}


def docker(*args, timeout):
    try:
        result = subprocess.run(["docker", *args], capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return result.stdout if result.returncode == 0 else None


def to_bytes(text):
    """'85.3MiB' -> 89443532; None when unreadable."""
    match = re.fullmatch(r"\s*([\d.]+)\s*([A-Za-z]+)\s*", text or "")
    if not match or match.group(2).upper() not in UNITS:
        return None
    return int(float(match.group(1)) * UNITS[match.group(2).upper()])


def main():
    if not shutil.which("docker"):
        return {"running": []}
    listing = docker("ps", "--format", '{{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Label "com.docker.compose.project"}}', timeout=5)
    if not listing:
        return {"running": []}

    running = []
    for line in listing.splitlines():
        name, image, status, project = (line.split("\t") + [""] * 4)[:4]
        running.append({"name": name, "image": image, "status": status, "project": project})

    # Memory per container; `docker stats` samples for about a second, so only when something runs.
    stats = docker("stats", "--no-stream", "--format", "{{.Name}}\t{{.MemUsage}}", timeout=10) or ""
    memory = {}
    for line in stats.splitlines():
        name, _, usage = line.partition("\t")
        memory[name] = to_bytes(usage.split("/")[0])
    for container in running:
        container["memBytes"] = memory.get(container["name"])
    return {"running": running}


if __name__ == "__main__":
    print(json.dumps(main(), separators=(",", ":")))
