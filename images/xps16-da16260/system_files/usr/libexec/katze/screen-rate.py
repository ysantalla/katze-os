#!/usr/bin/python3 -I
"""The laptop's panel at 60 Hz on battery, and back to what it was on AC.

PowerDevil runs it when it enters a power state (ProfileLoadCommand in /etc/xdg/powerdevilrc,
which the user's Power Management settings replace):
    screen-rate.py battery    a panel above 65 Hz goes to the mode of the same size nearest 60 Hz
    screen-rate.py ac         a panel still in the mode this script chose goes back to the one it had

Half the frames is less work for every program that draws and for the compositor: on 2026-12-23
the XPS used about 13 W at 60 Hz and 19 W at 120 Hz, in three turns of 45 s with a changing load.
What it did is kept in ~/.local/state/katze/screen-rate.json, since KWin remembers the mode across
sessions. A mode the user picked in between is left alone.
"""
import json
import os
import subprocess
import sys

STATE = os.path.join(
    os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "katze", "screen-rate.json"
)
TARGET = 60
PANEL = 7  # KScreen's output type for a laptop's own panel


def key(mode):
    return [mode["size"]["width"], mode["size"]["height"], round(mode["refreshRate"], 2)]


def same(a, b):
    return a[:2] == b[:2] and abs(a[2] - b[2]) < 0.5


def main():
    if len(sys.argv) != 2 or sys.argv[1] not in ("battery", "ac"):
        sys.exit(__doc__)
    try:
        with open(STATE) as file:
            state = json.load(file)
    except (OSError, ValueError):
        state = {}
    before = json.dumps(state, sort_keys=True)
    config = json.loads(subprocess.run(["kscreen-doctor", "-j"], check=True, capture_output=True, text=True).stdout)

    for output in config["outputs"]:
        name = output["name"]
        if output.get("type") != PANEL or not output.get("enabled"):
            continue
        modes = {mode["id"]: mode for mode in output["modes"]}
        current = modes.get(output.get("currentModeId"))
        if current is None:
            continue
        wanted = None
        if sys.argv[1] == "battery":
            slower = [
                mode
                for mode in modes.values()
                if mode["size"] == current["size"] and abs(mode["refreshRate"] - TARGET) <= 5
            ]
            if current["refreshRate"] > TARGET + 5 and slower:
                wanted = min(slower, key=lambda mode: abs(mode["refreshRate"] - TARGET))
                state[name] = {"from": key(current), "to": key(wanted)}
        elif name in state:
            record = state.pop(name)
            if same(key(current), record["to"]):
                wanted = next((mode for mode in modes.values() if same(key(mode), record["from"])), None)
        if wanted:
            subprocess.run(["kscreen-doctor", f"output.{name}.mode.{wanted['id']}"], check=True, capture_output=True)
            print(f"{name}: {current['name']} -> {wanted['name']}")

    if json.dumps(state, sort_keys=True) != before:
        os.makedirs(os.path.dirname(STATE), exist_ok=True)
        with open(STATE + ".new", "w") as file:
            json.dump(state, file)
        os.replace(STATE + ".new", STATE)


if __name__ == "__main__":
    main()
