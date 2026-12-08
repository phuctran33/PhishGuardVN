"""Install and exercise the exact release APK on a disposable emulator."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import time
from xml.etree import ElementTree

PACKAGE = "com.phishguardvn.phishguard_android"
ACTIVITY = PACKAGE + "/.MainActivity"


def smoke(serial: str, apk: Path, output: Path):
    def adb(*args, binary=False):
        return subprocess.check_output(
            ["adb", "-s", serial, *args],
            text=not binary,
            timeout=30,
        )

    def hierarchy():
        adb("shell", "uiautomator", "dump", "/sdcard/pgvn-smoke.xml")
        return ElementTree.fromstring(adb("shell", "cat", "/sdcard/pgvn-smoke.xml"))

    def wait_for(label, *, tap=False, scroll=False, exact=False):
        def contains_label(node):
            names = (node.get("text", ""), node.get("content-desc", ""))
            if exact:
                return label in names
            return any(label.casefold() in name.casefold() for name in names)

        for attempt in range(7):
            tree = hierarchy()
            matches = [node for node in tree.iter("node") if contains_label(node)]
            if matches:
                if tap:
                    exact_matches = [node for node in matches if label in (node.get("text"), node.get("content-desc"))]
                    node = next((entry for entry in exact_matches if entry.get("clickable") == "true"),
                                (exact_matches or matches)[0])
                    x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.attrib["bounds"]))
                    adb("shell", "input", "tap", str((x1 + x2) // 2), str((y1 + y2) // 2))
                return tree
            if scroll and attempt >= 1:
                bounds = tree.find("node").get("bounds", "")
                _, _, width, height = map(int, re.findall(r"\d+", bounds))
                adb("shell", "input", "swipe", str(width // 2), str(height * 3 // 4),
                    str(width // 2), str(height // 3), "400")
            time.sleep(0.4)
        ElementTree.ElementTree(tree).write(output / "android-failure.xml", encoding="utf-8")
        screenshot("android-failure")
        raise AssertionError(f"Missing Android UI label {label!r}")

    def screenshot(name):
        output.joinpath(name + ".png").write_bytes(adb("exec-out", "screencap", "-p", binary=True))

    def launch_share(value):
        adb("shell", "am", "start", "-W", "-n", ACTIVITY, "-a", "android.intent.action.SEND",
            "-t", "text/plain", "--es", "android.intent.extra.TEXT", value)

    output.mkdir(parents=True, exist_ok=True)
    digest = hashlib.sha256(apk.read_bytes()).hexdigest()
    def setting(name):
        return adb("shell", "settings", "get", "global", name).strip()

    network, wifi = setting("airplane_mode_on"), setting("wifi_on")
    adb("install", "-r", str(apk))
    adb("shell", "input", "keyevent", "KEYCODE_WAKEUP")
    adb("shell", "wm", "dismiss-keyguard")
    try:
        adb("shell", "cmd", "connectivity", "airplane-mode", "enable")
        adb("shell", "svc", "wifi", "disable")
        assert setting("airplane_mode_on") == "1"
        assert setting("wifi_on") == "0"
        adb("shell", "am", "force-stop", PACKAGE)
        adb("shell", "am", "start", "-W", "-n", ACTIVITY)
        wait_for("Kiểm tra link trước khi mở")
        wait_for("Cài đặt giao diện", tap=True)
        wait_for("Sáng", tap=True)
        wait_for("Kiểm tra link trước khi mở")
        screenshot("android-light")
        wait_for("Cài đặt giao diện", tap=True)
        wait_for("Tối", tap=True)
        wait_for("Kiểm tra link trước khi mở")
        screenshot("android-dark")
        adb("shell", "am", "force-stop", PACKAGE)
        launch_share("https://example.org/offline-check")
        wait_for("Đã nhận URL từ chia sẻ")
        wait_for("Phân tích URL", tap=True, scroll=True, exact=True)
        wait_for("Chưa phát hiện dấu hiệu rõ ràng", scroll=True)
        wait_for("Hostname đã kiểm tra", scroll=True)
        wait_for("example.org", scroll=True, exact=True)
        screenshot("android-offline-result")
        adb("shell", "am", "force-stop", PACKAGE)
        launch_share("https://vietcombank-verify.example.net/login/secure")
        wait_for("Đã nhận URL từ chia sẻ")
        wait_for("Teacher v2", tap=True, scroll=True, exact=True)
        wait_for("Phân tích URL", tap=True, scroll=True, exact=True)
        wait_for("Nguy cơ cao", scroll=True)
        screenshot("android-offline-teacher")
        invalid = "https://example.org:65536/"
        launch_share(invalid)
        wait_for("Đã nhận URL từ chia sẻ")
        wait_for(invalid, scroll=True, exact=True)
        wait_for("Phân tích URL", tap=True, scroll=True, exact=True)
        wait_for("Chưa thể đánh giá đầy đủ", scroll=True)
        wait_for("Không phân loại được", scroll=True)
        screenshot("android-invalid-url")
    finally:
        adb("shell", "rm", "-f", "/sdcard/pgvn-smoke.xml")
        if network != "1":
            adb("shell", "cmd", "connectivity", "airplane-mode", "disable")
        if wifi in {"1", "2", "3"}:
            adb("shell", "svc", "wifi", "enable")

    result = {
        "apk": apk.name, "sha256": digest,
        "android_api": adb("shell", "getprop", "ro.build.version.sdk").strip(),
        "abi": adb("shell", "getprop", "ro.product.cpu.abi").strip(),
        "checks": ["app launch", "light/dark theme", "offline Student after cold share",
                   "offline Teacher warning after cold share", "inconclusive invalid port after warm share"],
    }
    output.joinpath("android-smoke.json").write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps(result))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apk", type=Path)
    parser.add_argument("--serial", default="emulator-5554")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if not re.fullmatch(r"emulator-\d+", args.serial):
        parser.error("Use a disposable Android emulator")
    smoke(args.serial, args.apk, args.output)


if __name__ == "__main__":
    main()
