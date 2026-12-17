#!/usr/bin/env python3
"""Load the mod in an isolated standalone Factorio client and capture the GUI.

The Steam client is refused on purpose: launching it notifies Steam contacts.
FACTORIO_GUI_BIN overrides the client; RP_EXTRA_MODS lists extra mod zips to load
(space separated, e.g. a Py install) and RP_VISUAL_LUA another driver script.
"""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
FILES = ("info.json", "control.lua", "data.lua", "scripts", "locale", "graphics", "thumbnail.png")
DEFAULT_BIN = ROOT.parent / "todo/.tools/factorio-standalone/bin/x64/factorio"


def complete_png(path):
    try:
        with Path(path).open("rb") as image:
            signature = image.read(8)
            image.seek(-12, 2)
            ending = image.read(12)
        return signature == b"\x89PNG\r\n\x1a\n" and ending == b"\x00\x00\x00\x00IEND\xaeB`\x82"
    except OSError:
        return False


def stage(target, driver):
    target.mkdir(parents=True)
    for name in FILES:
        source = ROOT / name
        if source.is_dir():
            shutil.copytree(source, target / name)
        elif source.exists():
            shutil.copy2(source, target / name)
    shutil.copy2(driver, target / "visual.lua")
    with (target / "control.lua").open("a") as control:
        control.write('\nrequire("visual")\n')


def main():
    binary = Path(os.environ.get("FACTORIO_GUI_BIN", DEFAULT_BIN)).resolve()
    if any(part.lower() in ("steamapps", ".steam") for part in binary.parts) or (binary.parent / "libsteam_api.so").exists():
        raise SystemExit("Client Steam refusé : utiliser un client autonome Factorio 2.1.")
    if not binary.is_file():
        raise SystemExit("Client autonome absent : définir FACTORIO_GUI_BIN.")
    env = dict(os.environ)
    for key in ("SteamAppId", "SteamGameId", "SteamOverlayGameId", "DISPLAY", "WAYLAND_DISPLAY"):
        env.pop(key, None)
    env["SDL_VIDEODRIVER"] = "offscreen"
    driver = Path(os.environ.get("RP_VISUAL_LUA", ROOT / "tests/visual.lua")).resolve()
    extra = [Path(p) for p in os.environ.get("RP_EXTRA_MODS", "").split()]
    timeout = int(os.environ.get("RP_TIMEOUT", "120"))
    output = ROOT / "tests/visual-output"
    output.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="rp-visual-") as directory:
        work = Path(directory)
        mods, write = work / "mods", work / "write"
        write.mkdir()
        stage(mods / "recipe-planner", driver)
        names = {"recipe-planner"}
        for zip_path in extra:
            shutil.copy2(zip_path, mods / zip_path.name)
            names.add(zip_path.name.rsplit("_", 1)[0])
        builtin = {p.parent.name for p in (binary.parents[2] / "data").glob("*/info.json")}
        enabled = {"base"} | names
        (mods / "mod-list.json").write_text(json.dumps({"mods": [
            {"name": name, "enabled": name in enabled} for name in sorted((builtin - {"core"}) | names)
        ]}))
        config = work / "config.ini"
        config.write_text(f"[path]\nread-data={binary.parents[2] / 'data'}\nwrite-data={write}\n"
                          f"[general]\nlocale={os.environ.get('RP_LOCALE', 'fr')}\n[other]\ncheck-updates=false\n"
                          "[interface]\nui-scale-mode=manual-pixels\ncustom-ui-scale=1\n"
                          "[graphics]\nfull-screen=false\ngraphics-quality=normal\nmax-threads=4\n")
        base = [str(binary), "--config", str(config), "--mod-directory", str(mods), "--disable-audio"]
        created = subprocess.run(base + ["--create", str(work / "test.zip")], env=env,
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=timeout * 3)
        (output / "create.log").write_text(created.stdout)
        if created.returncode:
            raise SystemExit(created.stdout[-6000:])
        marker = write / "script-output/rp-visual-result.txt"
        log_path = output / "visual.log"
        with log_path.open("w") as log:
            process = subprocess.Popen(base + ["--window-size", "1600x1000", "--force-graphics-preset", "very-low",
                                               "--load-game", str(work / "test.zip")], env=env,
                                       stdout=log, stderr=subprocess.STDOUT)
            try:
                deadline = time.monotonic() + timeout * 3
                while time.monotonic() < deadline and not marker.exists() and process.poll() is None:
                    if "Exception at tick" in log_path.read_text(errors="replace"):
                        break
                    time.sleep(0.3)
                time.sleep(1)
            finally:
                if process.poll() is None:
                    process.terminate()
                    try:
                        process.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        process.kill()
        shots = sorted((write / "script-output").glob("*.png")) if (write / "script-output").exists() else []
        for shot in shots:
            if complete_png(shot):
                shutil.copy2(shot, output / shot.name)
                print(output / shot.name)
        factorio_log = write / "factorio-current.log"
        if factorio_log.exists():
            shutil.copy2(factorio_log, output / "factorio-current.log")
        if not marker.is_file():
            print(log_path.read_text()[-6000:])
            raise SystemExit("Le pilote de test n'a pas terminé : voir tests/visual-output/.")
        print(marker.read_text().strip())


if __name__ == "__main__":
    main()
