#!/usr/bin/env python3
"""Build and run Peano on a local iOS Simulator. No signing or downloads."""
import argparse
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent


def run(*args):
    subprocess.run(args, cwd=ROOT, check=True)


def simulator(family):
    data = subprocess.check_output(
        ["xcrun", "simctl", "list", "devices", "available", "--json"]
    )
    options = []
    for runtime, devices in json.loads(data)["devices"].items():
        if ".iOS-" not in runtime:
            continue
        version = tuple(int(v) for v in runtime.split(".iOS-")[-1].split("-") if v.isdigit())
        if not version or version[0] < 17:
            continue
        for device in devices:
            if family not in device["name"] and family not in device.get("deviceTypeIdentifier", ""):
                continue
            score = (device["state"] == "Booted", version, "11-inch" in device["name"], "Air" in device["name"])
            options.append((score, device))
    if not options:
        sys.exit(f"没有可用的 {family} 模拟器。请在 Xcode 安装 iOS 17 或更高版本模拟器，并添加设备。")
    return max(options, key=lambda item: item[0])[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", default="iPad", choices=("iPad", "iPhone"))
    parser.add_argument("--test", action="store_true", help="运行应用集成和界面测试")
    parser.add_argument("--hidden", action="store_true", help="不主动打开模拟器窗口")
    opts = parser.parse_args()
    device = simulator(opts.device)
    uid = device["udid"]
    derived = ROOT / "output" / "Simulator" / opts.device
    print(f"正在准备 {device['name']}，首次构建可能需要几分钟。", flush=True)
    run("xcrun", "simctl", "bootstatus", uid, "-b")
    if not opts.hidden:
        run("open", "-a", "Simulator", "--args", "-CurrentDeviceUDID", uid)
    build = [
        "xcodebuild", "-project", "Peano.xcodeproj", "-scheme", "Peano",
        "-configuration", "Debug", "-sdk", "iphonesimulator",
        "-destination", f"platform=iOS Simulator,id={uid}",
        "-derivedDataPath", str(derived),
    ]
    if opts.test:
        run(*build, "-parallel-testing-enabled", "NO", "-test-timeouts-enabled", "YES",
            "-default-test-execution-time-allowance", "180", "test")
        return
    run(*build, "-quiet", "build")
    bundle = derived / "Build" / "Products" / "Debug-iphonesimulator" / "Peano.app"
    run("xcrun", "simctl", "install", uid, str(bundle))
    run("xcrun", "simctl", "launch", "--terminate-running-process", uid,
        "studio.peano.practice", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN")
    print("Peano 已启动。点一下亮起的键即可练习。蓝牙 MIDI 配对请使用真机。")


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
    except FileNotFoundError:
        sys.exit("需要安装完整的 Xcode 并完成首次启动设置。")
