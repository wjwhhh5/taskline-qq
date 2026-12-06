#!/usr/bin/env python3
"""Cross-platform packager for Windows (.exe zip) and macOS (.app zip) via PyInstaller.

Usage:
  python3 pc_collector/build_package.py
Outputs release-ready archive under pc_collector/dist/.
"""

from __future__ import annotations

import os
import platform
import shutil
import subprocess
import sys
import zipfile


COLLECTOR_DIR = os.path.dirname(os.path.abspath(__file__))
REPO_ROOT = os.path.dirname(COLLECTOR_DIR)
IOS_WEB_DIR = os.path.join(REPO_ROOT, "ios_web_app")
DIST_DIR = os.path.join(COLLECTOR_DIR, "dist")
BUILD_DIR = os.path.join(COLLECTOR_DIR, "build")


def _zip_directory(src_dir: str, zip_path: str) -> None:
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for root, _, files in os.walk(src_dir):
            for fname in files:
                full = os.path.join(root, fname)
                rel = os.path.relpath(full, os.path.dirname(src_dir))
                zf.write(full, rel)


def _zip_files(items: list[tuple[str, str]], zip_path: str) -> None:
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for src, arcname in items:
            if os.path.isdir(src):
                for root, _, files in os.walk(src):
                    for fname in files:
                        full = os.path.join(root, fname)
                        rel = os.path.join(arcname, os.path.relpath(full, src))
                        zf.write(full, rel)
            elif os.path.isfile(src):
                zf.write(src, arcname)


def main() -> int:
    os.makedirs(DIST_DIR, exist_ok=True)
    add_data_sep = ";" if sys.platform == "win32" else ":"
    add_data_arg = f"{IOS_WEB_DIR}{add_data_sep}ios_web_app"
    entry = os.path.join(COLLECTOR_DIR, "desktop_app.py")

    hidden_imports = [
        "extractors.models",
        "extractors.rule_filter",
        "extractors.deepseek_llm",
        "extractors.qq_napcat",
        "extractors.wechat_macos",
        "extractors.wechat_windows",
        "sync.cloud_sync",
        "sync.notifier",
        "web_preview.qr_svg",
        "web_preview.server",
    ]

    cmd = [
        sys.executable,
        "-m",
        "PyInstaller",
        "--noconfirm",
        "--clean",
        "--name",
        "TaskLineCollector",
        "--distpath",
        DIST_DIR,
        "--workpath",
        BUILD_DIR,
        "--specpath",
        BUILD_DIR,
        "--paths",
        COLLECTOR_DIR,
        "--add-data",
        add_data_arg,
    ]
    for mod in hidden_imports:
        cmd.extend(["--hidden-import", mod])

    if sys.platform == "darwin":
        cmd.extend(
            [
                "--windowed",
                "--osx-bundle-identifier",
                "com.taskline.collector",
            ]
        )
    elif sys.platform == "win32":
        cmd.extend(["--onefile", "--noconsole"])
    else:
        cmd.append("--onefile")

    cmd.append(entry)
    print("Running:", " ".join(cmd), flush=True)
    subprocess.run(cmd, check=True)

    arch = platform.machine().lower()
    if sys.platform == "darwin":
        app_path = os.path.join(DIST_DIR, "TaskLineCollector.app")
        out_zip = os.path.join(DIST_DIR, f"TaskLineCollector-macOS-{arch}.zip")
        if os.path.exists(out_zip):
            os.remove(out_zip)
        # Use macOS `ditto` to preserve Mach-O permissions, symlinks, and bundle metadata cleanly
        subprocess.run(
            ["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", app_path, out_zip],
            check=True,
        )
        print(f"Built macOS package: {out_zip}")
    elif sys.platform == "win32":
        exe_path = os.path.join(DIST_DIR, "TaskLineCollector.exe")
        out_zip = os.path.join(DIST_DIR, "TaskLineCollector-Windows-x64.zip")
        if os.path.exists(out_zip):
            os.remove(out_zip)
        _zip_files(
            [
                (exe_path, "TaskLineCollector-Windows/TaskLineCollector.exe"),
                (os.path.join(COLLECTOR_DIR, "README.md"), "TaskLineCollector-Windows/README.md"),
                (
                    os.path.join(COLLECTOR_DIR, "scripts", "install_windows_startup.ps1"),
                    "TaskLineCollector-Windows/install_windows_startup.ps1",
                ),
            ],
            out_zip,
        )
        print(f"Built Windows package: {out_zip}")
    else:
        bin_path = os.path.join(DIST_DIR, "TaskLineCollector")
        out_zip = os.path.join(DIST_DIR, f"TaskLineCollector-Linux-{arch}.zip")
        _zip_files([(bin_path, "TaskLineCollector")], out_zip)
        print(f"Built Linux package: {out_zip}")

    shutil.rmtree(BUILD_DIR, ignore_errors=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
