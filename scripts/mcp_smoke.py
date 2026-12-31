#!/usr/bin/env python3
"""End-to-end check of vofocus-mcp, speaking MCP over stdio like an agent's client.

    swift build --package-path Host
    scripts/mcp_smoke.py                              # iOS 27 Simulator
    VOFOCUS_DEVICE=<UDID or name> scripts/mcp_smoke.py  # a connected, unlocked device

Starts the runner through the MCP server, installs and drives the demo app, and stops
the runner. Prints PASS/FAIL per check and exits 1 on any failure.
"""
import json
import os
import pathlib
import re
import select
import shutil
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
# VOFOCUS_MCP checks another build, such as an install: VOFOCUS_MCP=/tmp/x/bin/vofocus-mcp
SERVER = pathlib.Path(os.environ.get("VOFOCUS_MCP") or ROOT / "Host/.build/debug/vofocus-mcp")
SIM_NAME = os.environ.get("SIM_NAME", "iPhone 18 Pro")
DEVICE = os.environ.get("VOFOCUS_DEVICE") or None
if DEVICE:
    DERIVED = "build/DerivedData-device"
    DEMO_APP = ROOT / DERIVED / "Build/Products/Debug-iphoneos/DemoApp.app"
else:
    DERIVED = "build/DerivedData"
    DEMO_APP = ROOT / DERIVED / "Build/Products/Debug-iphonesimulator/DemoApp.app"

failures = 0


def check(description, ok, detail=""):
    global failures
    print(f"  {'PASS' if ok else 'FAIL'}  {description}")
    if not ok:
        failures += 1
        print("        " + str(detail)[:600].replace("\n", "\n        "))


class Client:
    def __init__(self):
        self.log = open(ROOT / "build/mcp-server.log", "w")
        self.proc = subprocess.Popen(
            [str(SERVER)], cwd=ROOT, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            stderr=self.log, env={**os.environ, "VOFOCUS_SIMULATOR": SIM_NAME, "VOFOCUS_DEVICE": DEVICE or ""})
        self.next_id = 1

    def send(self, message):
        self.proc.stdin.write((json.dumps(message) + "\n").encode())
        self.proc.stdin.flush()

    def request(self, method, params=None, timeout=300):
        request_id = self.next_id
        self.next_id += 1
        self.send({"jsonrpc": "2.0", "id": request_id, "method": method, "params": params or {}})
        deadline = time.time() + timeout
        while time.time() < deadline:
            ready, _, _ = select.select([self.proc.stdout], [], [], deadline - time.time())
            if not ready:
                break
            line = self.proc.stdout.readline()
            if not line:
                raise RuntimeError("server closed stdout")
            message = json.loads(line)
            if message.get("id") == request_id:
                if "error" in message:
                    raise RuntimeError(message["error"])
                return message["result"]
        raise TimeoutError(f"{method} timed out")

    def tool(self, name, **arguments):
        result = self.request("tools/call", {"name": name, "arguments": arguments})
        text = "".join(part.get("text", "") for part in result["content"])
        return text, bool(result.get("isError"))

    def close(self):
        self.proc.stdin.close()
        self.proc.wait(timeout=60)
        self.log.close()


def tool_json(client, name, **arguments):
    text, is_error = client.tool(name, **arguments)
    try:
        return json.loads(text), is_error
    except json.JSONDecodeError:
        return {"text": text}, is_error


def main():
    print(f"== Building demo app for {'device ' + DEVICE if DEVICE else 'Simulator ' + SIM_NAME}")
    helper = f'device_destination "{DEVICE}"' if DEVICE else "sim_destination"
    destination = subprocess.run(
        ["bash", "-c", f". scripts/lib.sh && {helper}"], cwd=ROOT, check=True,
        capture_output=True, text=True, env={**os.environ, "SIM_NAME": SIM_NAME}).stdout.strip()
    subprocess.run(
        ["xcodebuild", "build", "-project", "VOFocus.xcodeproj", "-scheme", "DemoApp",
         "-destination", destination, "-derivedDataPath", DERIVED, "-allowProvisioningUpdates",
         "-quiet"],
        cwd=ROOT, check=True)
    prefix = "dev.vofocus"
    for config in ("Config/Project.xcconfig", "Config/Local.xcconfig"):
        path = ROOT / config
        if path.exists():
            match = re.search(r"^VOFOCUS_BUNDLE_PREFIX\s*=\s*(\S+)", path.read_text(), re.M)
            prefix = match.group(1) if match else prefix
    bundle_id = f"{prefix}.DemoApp"

    client = Client()
    try:
        print("== MCP handshake")
        init = client.request("initialize", {
            "protocolVersion": "2025-06-18", "capabilities": {},
            "clientInfo": {"name": "mcp_smoke", "version": "0"}})
        client.send({"jsonrpc": "2.0", "method": "notifications/initialized"})
        check("server identifies as vofocus", init["serverInfo"]["name"] == "vofocus", init)
        tools = [t["name"] for t in client.request("tools/list")["tools"]]
        shots = os.environ.get("VOFOCUS_SCREENSHOTS") == "1"
        recording = os.environ.get("VOFOCUS_RECORDING") == "1"
        expected = 19 + (1 if shots else 0) + (2 if recording else 0)
        check(f"lists {expected} tools", len(tools) == expected, tools)

        print("== Runner")
        text, is_error = client.tool("vo_move", direction="next")
        check("tools fail clearly before the runner starts",
              is_error and ("runner_start" in text or "noSession" in text), text)
        started = time.time()
        text, is_error = client.tool("runner_start", wait=60)
        while not is_error and text.startswith("starting") and time.time() - started < 600:
            time.sleep(5)
            text, is_error = client.tool("runner_status")
        check(f"runner ready ({int(time.time() - started)} s)", text.startswith("ready"), text)
        # "Lowered ..." or, when VoiceOver is still off, "Lowering ... once VoiceOver is on".
        lowered = "Lowered the device's volume" in text or "Lowering the device's volume" in text
        check("the volume step didn't fail", "Couldn't lower" not in text, text)
        if not os.environ.get("VOFOCUS_DEVICE"):
            check("the Simulator's volume is left alone", not lowered, text)

        text, is_error = client.tool("app_install", path=str(DEMO_APP))
        check("app_install", not is_error, text)

        if os.environ.get("VOFOCUS_APPS"):
            print("== App allowlist (VOFOCUS_APPS)")
            text, is_error = client.tool("app_launch", bundleId="com.apple.Preferences")
            check("app_launch refuses an app VOFOCUS_APPS doesn't list", is_error and "VOFOCUS_APPS" in text, text)
            text, is_error = client.tool("app_terminate", bundleId="com.apple.Preferences")
            check("app_terminate refuses it too", is_error and "VOFOCUS_APPS" in text, text)

        print("== Focus order")
        session, is_error = tool_json(client, "app_launch", bundleId=bundle_id,
                                      arguments=["-VOScenario", "static"])
        check("app_launch", not is_error, session)
        walk, _ = tool_json(client, "vo_walk")
        words = [re.search(r"Lighthouse Keeper|One|Two|Three", s).group(0) for s in walk.get("stops", [])
                 if re.search(r"Lighthouse Keeper|One|Two|Three", s)]
        check("vo_walk: heading, Chapter One, Two, Three", words == ["Lighthouse Keeper", "One", "Two", "Three"], walk)

        print("== Long screen: rewind, headings read alike, custom actions")
        tool_json(client, "app_launch", bundleId=bundle_id, arguments=["-VOScenario", "sections"])
        tool_json(client, "vo_focus", element={"identifier": "done"})
        walk, _ = tool_json(client, "vo_walk", max=3)
        stops = walk.get("stops", [])
        check("vo_walk max 3 from the bottom starts at the top", bool(stops) and "Deliveries" in stops[0], walk)
        walk, _ = tool_json(client, "vo_walk", until="notes")
        check("vo_walk until stops at Notes", walk.get("found") is True and "Notes" in walk["stops"][-1], walk)
        rotor, is_error = tool_json(client, "vo_rotor", item="Headings", list=True)
        names = [re.search(r"Deliveries|Details|Notes", i).group(0) for i in rotor.get("items", [])
                 if re.search(r"Deliveries|Details|Notes", i)]
        check("vo_rotor list: Deliveries, Details, Details, Notes",
              not is_error and names == ["Deliveries", "Details", "Details", "Notes"], rotor)
        focus, _ = tool_json(client, "vo_focus", element={"identifier": "sectionsScroll"})
        check("vo_focus on a scroll view says VoiceOver focused something inside",
              "doesn't focus as one element" in (focus.get("note") or ""), focus)
        text, is_error = client.tool("vo_activate", element={"identifier": "sectionsScroll"})
        check("vo_activate on a scroll view refuses", is_error and "Give an element inside it" in text, text)
        done, is_error = tool_json(client, "vo_activate", element={"label": "Done"})
        check("vo_activate on a button inside the scroll view works",
              not is_error and "heard" in done, done)
        tool_json(client, "vo_rotor", item="Actions")
        tool_json(client, "vo_focus", element={"identifier": "message"})
        heard = [tool_json(client, "vo_swipe", direction="down")[0].get("utterance") or "" for _ in range(4)]
        check("vo_swipe down reads each custom action",
              all(any(a in h for h in heard) for a in ["Reply", "Archive", "Flag"]), heard)

        print("== Containers rotor at different depths")
        tool_json(client, "app_launch", bundleId=bundle_id, arguments=["-VOScenario", "nested"])
        tool_json(client, "vo_focus", element={"label": "Pine Valley"})
        tool_json(client, "vo_rotor", item="Containers")
        heard = [tool_json(client, "vo_swipe", direction="down")[0].get("utterance") or "" for _ in range(3)]
        check("Containers from the top skips the containers nested in a section",
              [h.split(" ")[0] for h in heard] == ["Summary", "Hourly", "Forecast"], heard)
        tool_json(client, "vo_focus", element={"labelContains": "Tue,"})
        swipe, _ = tool_json(client, "vo_swipe", direction="down")
        check("Containers from inside a nested container goes to its sibling",
              "Details list" in (swipe.get("utterance") or ""), swipe)
        tool_json(client, "vo_focus", element={"label": "Done"})
        swipe, _ = tool_json(client, "vo_swipe", direction="down")
        check("vo_swipe says when VoiceOver said nothing new",
              "said nothing new" in (swipe.get("note") or ""), swipe)

        if shots:
            print("== Screenshot (VOFOCUS_SCREENSHOTS=1)")
            result = client.request("tools/call", {"name": "screenshot", "arguments": {}})
            kinds = [part.get("type") for part in result["content"]]
            image = next((part for part in result["content"] if part.get("type") == "image"), {})
            check("screenshot returns a JPEG", "image" in kinds and image.get("mimeType") == "image/jpeg"
                  and len(image.get("data", "")) > 1000, kinds)

        if recording:
            print("== Screen recording (VOFOCUS_RECORDING=1)")
            text, is_error = client.tool("record_stop")
            check("record_stop before record_start fails clearly", is_error and "record_start" in text, text)
            text, is_error = client.tool("record_start", maxMinutes=2)
            check("record_start", not is_error and text.startswith("Recording"), text)
            tool_json(client, "app_launch", bundleId=bundle_id, arguments=["-VOScenario", "static"])
            # Moving back from the first element: the Simulator plays the boundary sound;
            # on a device (iOS 27.2) VoiceOver reads the element again. Either way focus
            # stays, so the three nexts below still land on Chapter One, Two and Three.
            client.tool("vo_move", direction="previous")
            for _ in range(3):
                client.tool("vo_move", direction="next")
            text, is_error = client.tool("record_stop")
            video = re.search(r"Video: (.+?) \(", text)
            captions = re.search(r"Captions: (.+)", text)
            check("record_stop saves a video", not is_error and video and os.path.getsize(video.group(1)) > 10_000, text)
            check("and captions of what VoiceOver said",
                  captions and "-->" in pathlib.Path(captions.group(1).strip()).read_text(), text)
            check("and what was heard after each call",
                  "Heard" in text and re.search(r"heard \".*(lighthouse|keeper|chapter|one|two|three)", text, re.I) is not None, text)
            # Sounds in a recording are heard only sometimes (one that overlaps speech is
            # missed), so they're reported, not checked.
            sounds = sorted(set(re.findall(r"; sounds: ([^\n]+)", text)))
            print(f"  INFO  sounds heard: {', '.join(sounds) if sounds else 'none'}")
            # Each move's speech under that move, not the one before (#21). The
            # transcriber can drop or mishear a word, so: every number heard under a
            # move is that move's own, and at least two of the three moves have theirs.
            numbers = {"one": 0, "1": 0, "two": 1, "2": 1, "to": 1, "too": 1, "three": 2, "3": 2}
            moves = [re.findall(r"[a-z0-9]+", line.lower())
                     for line in re.findall(r'vo_move next: heard (nothing|"[^"]*")', text)]
            heard = [[numbers[word] for word in words if word in numbers] for words in moves]
            check("each move's speech is under that move",
                  len(moves) == 3 and all(n == i for i, found in enumerate(heard) for n in found)
                  and sum(i in found for i, found in enumerate(heard)) >= 2, text)
            if video:
                shutil.rmtree(pathlib.Path(video.group(1)).parent, ignore_errors=True)

        print("== labelContains")
        tool_json(client, "app_launch", bundleId=bundle_id, arguments=["-VOScenario", "forecast"])
        text, is_error = client.tool("vo_activate", element={"labelContains": "forecast"})
        check("labelContains matching separate elements is ambiguous", is_error and "ambiguous" in text, text)
        text, is_error = client.tool("vo_activate", element={"labelContains": "Sat"})
        check("labelContains matching a row and its text is ambiguous, listing both",
              is_error and "ambiguous" in text and "(button)" in text and "(staticText)" in text, text)
        activated, is_error = tool_json(client, "vo_activate", element={"labelContains": "Sat,", "type": "button"})
        check("labelContains with type picks the row",
              not is_error and activated.get("screenChanged") is True, activated)

        print("== Activate an element: focus moves there first")
        tool_json(client, "app_launch", bundleId=bundle_id, arguments=["-VOScenario", "counter"])
        tool_json(client, "vo_focus", element={"identifier": "count"})
        activated, is_error = tool_json(client, "vo_activate", element={"identifier": "increment"})
        check("vo_activate on #increment", not is_error)
        # A press that didn't take (the iOS 27.3 Simulator sometimes drops the double tap)
        # says so: screenChanged false and a note. Report it here rather than as the
        # later checks failing.
        check("the press took (screenChanged)", activated.get("screenChanged") is True, activated)
        speech, _ = tool_json(client, "vo_speech")
        check("VoiceOver focus moved to Add one", "Add one" in speech.get("utterance", ""), speech)
        tree, _ = client.tool("ui_tree")
        check("count went up", '"Quantity: 1"' in tree, tree)

        print("== Programmatic focus")
        for scenario, trigger, expected in [("uikit-banner", "save", "Saved successfully"),
                                            ("swiftui-error", "submit", "Name is required")]:
            tool_json(client, "app_launch", bundleId=bundle_id, arguments=["-VOScenario", scenario])
            focus, _ = tool_json(client, "vo_focus", element={"identifier": trigger})
            check(f"{scenario}: vo_focus on #{trigger}", "utterance" in focus, focus)
            activated, is_error = tool_json(client, "vo_activate")
            check(f"{scenario}: vo_activate", not is_error)
            check(f"{scenario}: the press took (screenChanged)", activated.get("screenChanged") is True, activated)
            speech, is_error = tool_json(client, "vo_speech", contains=expected, timeout=5)
            check(f"{scenario}: VoiceOver lands on \"{expected}\"", not is_error, speech)

        print("== Tree")
        text, is_error = client.tool("ui_tree")
        check("ui_tree outline shows the error text", 'staticText "Name is required" #error' in text, text)

        print("== Posture")
        posture, is_error = tool_json(client, "device_posture")
        check("device_posture reads the orientation", not is_error and "orientation" in posture, posture)
        before = posture.get("orientation")
        turned, is_error = tool_json(client, "device_posture", orientation="landscapeLeft")
        check("device_posture turns the device to landscapeLeft",
              not is_error and turned.get("orientation") == "landscapeLeft", turned)
        # Lying flat or unknown: turn the screen upright (faceUp alone wouldn't turn it back).
        upright = before if before in ("portrait", "portraitUpsideDown", "landscapeLeft", "landscapeRight") else "portrait"
        back, is_error = tool_json(client, "device_posture", orientation=upright)
        check(f"and back to {upright}", not is_error and back.get("orientation") == upright, back)

        print("== Covered element")
        # A tip covers Saturday's row: the double tap goes to the tip, and the response
        # has to say so instead of looking like it worked.
        tool_json(client, "app_launch", bundleId=bundle_id, arguments=["-VOScenario", "forecast", "-VOTip", "YES"])
        covered, is_error = tool_json(client, "vo_activate", element={"label": "Sat, 46°, 59°"})
        if not DEVICE:
            check("vo_activate names what covers the row", not is_error and "TipView" in (covered.get("note") or ""), covered)
            check("vo_activate says nothing changed", covered.get("screenChanged") is False, covered)
        else:
            # On a device the tap gets past the demo's tip and the sheet opens, and a
            # tap that changed the screen gets no covered note. Either outcome must be
            # stated: nothing changed and the tip named, or changed without a covered note.
            changed = covered.get("screenChanged")
            check("vo_activate reports the outcome",
                  not is_error and ((changed is False and "TipView" in (covered.get("note") or ""))
                                    or (changed is True and "TipView" not in (covered.get("note") or ""))), covered)
            if changed:
                tool_json(client, "app_launch", bundleId=bundle_id, arguments=["-VOScenario", "forecast", "-VOTip", "YES"])
        tool_json(client, "vo_activate", element={"identifier": "tip.close"})
        opened, is_error = tool_json(client, "vo_activate", element={"label": "Sat, 46°, 59°"})
        check("with the tip closed, the row opens", not is_error and opened.get("screenChanged") is True, opened)

        print("== Stop")
        text, is_error = client.tool("runner_stop")
        check("runner_stop exits cleanly", "exit status 0" in text, text)
        if lowered:
            check("runner_stop puts the volume back", "volume back to" in text and "Couldn't" not in text, text)
    finally:
        client.close()

    print()
    print("All checks passed" if failures == 0 else f"{failures} check(s) failed")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
