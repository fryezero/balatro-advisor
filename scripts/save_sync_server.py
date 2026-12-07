#!/usr/bin/env python3
"""
Lightweight LAN two-way save sync server for Balatro Advisor (Mac/PC <-> iPhone).

Syncs Balatro profile directories (1/, 2/, 3/: profile.jkr, meta.jkr, save.jkr)
between your Steam Balatro save folder and the standalone iOS Balatro Advisor app
over local Wi-Fi. Never touches settings.jkr (desktop vs mobile display settings).

Safety features:
  - Authenticated via X-Sync-Token (stored locally in ~/.config/balatro-advisor-sync/config.json)
  - Strict filename whitelist (only [1-3]/(profile|meta|save).jkr; DELETE only allows save.jkr)
  - CRC32 integrity verification on every upload
  - Atomic writes (.tmp + os.replace)
  - Automatic rolling backups in <save_dir>/SyncBackups/ before every overwrite or delete
  - Refuses writes while Steam Balatro.app is actively running (prevents clobbering)
"""

from __future__ import annotations

import argparse
import hmac
import json
import os
import plistlib
import re
import secrets
import shutil
import socket
import subprocess
import sys
import time
import urllib.request
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any
from urllib.parse import parse_qs, urlparse

DEFAULT_PORT = 18765
DEFAULT_SAVE_DIR = Path.home() / "Library/Application Support/Balatro"
DEFAULT_CONFIG_PATH = Path.home() / ".config/balatro-advisor-sync/config.json"
LAUNCHAGENT_LABEL = "com.balatro.advisor.savesync"
LAUNCHAGENT_PLIST = Path.home() / "Library/LaunchAgents" / f"{LAUNCHAGENT_LABEL}.plist"
LAUNCHAGENT_LOG = Path.home() / "Library/Logs/balatro-advisor-savesync.log"

ALLOWED_SYNC_RE = re.compile(r"^([123])/(profile|meta|save)\.jkr$")
ALLOWED_DELETE_RE = re.compile(r"^([123])/save\.jkr$")
MAX_UPLOAD_BYTES = 16 * 1024 * 1024  # 16 MB
MAX_BACKUPS = 40


def crc32_hex(data: bytes) -> str:
    return f"{zlib.crc32(data) & 0xFFFFFFFF:08x}"


def is_steam_balatro_running() -> bool:
    """Return True if the macOS Steam Balatro app appears to be running."""
    if sys.platform != "darwin":
        return False
    try:
        res = subprocess.run(
            ["ps", "-axo", "args"],
            capture_output=True,
            text=True,
            timeout=1.5,
            check=False,
        )
        for line in res.stdout.splitlines():
            if "/Balatro.app/Contents/MacOS/" in line:
                return True
    except Exception:
        return False
    return False


def backup_existing_file(save_dir: Path, rel: str) -> Path | None:
    target = save_dir / rel
    if not target.is_file():
        return None
    backup_dir = save_dir / "SyncBackups"
    backup_dir.mkdir(parents=True, exist_ok=True)
    stamp = time.strftime("%Y%m%d-%H%M%S")
    safe_name = rel.replace("/", "_")
    dst = backup_dir / f"{stamp}_{safe_name}"
    idx = 1
    while dst.exists():
        dst = backup_dir / f"{stamp}_{idx}_{safe_name}"
        idx += 1
    shutil.copy2(target, dst)

    # Prune oldest backups beyond MAX_BACKUPS
    try:
        backups = sorted(
            (p for p in backup_dir.iterdir() if p.is_file()),
            key=lambda p: p.stat().st_mtime,
            reverse=True,
        )
        for old in backups[MAX_BACKUPS:]:
            old.unlink(missing_ok=True)
    except Exception:
        pass
    return dst


def build_manifest_text(save_dir: Path, check_process: bool) -> str:
    now = time.time()
    running = 1 if (check_process and is_steam_balatro_running()) else 0
    lines = [
        f"SERVER_TIME\t{now:.3f}",
        f"BALATRO_OPEN\t{running}",
    ]
    for slot in ("1", "2", "3"):
        for fname in ("profile.jkr", "meta.jkr", "save.jkr"):
            rel = f"{slot}/{fname}"
            fpath = save_dir / rel
            if fpath.is_file():
                try:
                    data = fpath.read_bytes()
                    st = fpath.stat()
                    lines.append(
                        f"FILE\t{rel}\t{len(data)}\t{st.st_mtime:.3f}\t{crc32_hex(data)}"
                    )
                except OSError:
                    continue
    return "\n".join(lines) + "\n"


def make_handler(save_dir: Path, token: str, check_process: bool) -> type[BaseHTTPRequestHandler]:
    class SaveSyncHandler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, fmt: str, *args: Any) -> None:
            ts = time.strftime("%Y-%m-%d %H:%M:%S")
            sys.stdout.write(f"[{ts}] {self.address_string()} {fmt % args}\n")
            sys.stdout.flush()

        def _send_bytes(
            self,
            status: int,
            body: bytes,
            content_type: str = "text/plain; charset=utf-8",
            extra_headers: dict[str, str] | None = None,
        ) -> None:
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("X-Server-Time", f"{time.time():.3f}")
            self.send_header("Connection", "close")
            if extra_headers:
                for k, v in extra_headers.items():
                    self.send_header(k, v)
            self.end_headers()
            if body:
                self.wfile.write(body)

        def _check_auth(self) -> bool:
            if not token:
                return True
            got = self.headers.get("X-Sync-Token", "")
            if hmac.compare_digest(got, token):
                return True
            self._send_bytes(401, b"UNAUTHORIZED\n")
            return False

        def _parse_file_rel(self, path: str, pattern: re.Pattern[str]) -> str | None:
            if not path.startswith("/file/"):
                return None
            rel = path[len("/file/"):]
            if not pattern.match(rel):
                return None
            return rel

        def do_GET(self) -> None:
            parsed = urlparse(self.path)
            if parsed.path == "/health":
                payload = json.dumps(
                    {
                        "ok": True,
                        "version": 1,
                        "server_time": round(time.time(), 3),
                        "balatro_open": bool(check_process and is_steam_balatro_running()),
                    }
                ).encode("utf-8")
                self._send_bytes(200, payload, "application/json")
                return

            if not self._check_auth():
                return

            if parsed.path == "/manifest":
                text = build_manifest_text(save_dir, check_process)
                self._send_bytes(200, text.encode("utf-8"), "text/plain; charset=utf-8")
                return

            rel = self._parse_file_rel(parsed.path, ALLOWED_SYNC_RE)
            if rel is None:
                self._send_bytes(404, b"NOT_FOUND\n")
                return

            fpath = save_dir / rel
            if not fpath.is_file():
                self._send_bytes(404, b"FILE_MISSING\n")
                return

            try:
                data = fpath.read_bytes()
                st = fpath.stat()
            except OSError as exc:
                self._send_bytes(500, f"READ_ERROR: {exc}\n".encode("utf-8"))
                return

            self._send_bytes(
                200,
                data,
                "application/octet-stream",
                extra_headers={
                    "X-File-Size": str(len(data)),
                    "X-File-Mtime": f"{st.st_mtime:.3f}",
                    "X-File-CRC32": crc32_hex(data),
                },
            )

        def do_PUT(self) -> None:
            if not self._check_auth():
                return

            parsed = urlparse(self.path)
            qs = parse_qs(parsed.query)
            force = qs.get("force", ["0"])[0] == "1"

            rel = self._parse_file_rel(parsed.path, ALLOWED_SYNC_RE)
            if rel is None:
                self._send_bytes(400, b"INVALID_PATH\n")
                return

            if check_process and not force and is_steam_balatro_running():
                self._send_bytes(409, b"MAC_BALATRO_OPEN\n")
                return

            try:
                length = int(self.headers.get("Content-Length", "0"))
            except ValueError:
                self._send_bytes(400, b"BAD_CONTENT_LENGTH\n")
                return

            if length <= 0 or length > MAX_UPLOAD_BYTES:
                self._send_bytes(400, b"INVALID_SIZE\n")
                return

            data = self.rfile.read(length)
            if len(data) != length:
                self._send_bytes(400, b"INCOMPLETE_BODY\n")
                return

            actual_crc = crc32_hex(data)
            expected_crc = (self.headers.get("X-File-CRC32") or "").strip().lower()
            if expected_crc and expected_crc != actual_crc:
                self._send_bytes(400, b"CRC_MISMATCH\n")
                return

            target = save_dir / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            backup_existing_file(save_dir, rel)

            tmp = target.with_name(f".{target.name}.sync.tmp.{os.getpid()}")
            try:
                tmp.write_bytes(data)
                os.replace(tmp, target)
            except OSError as exc:
                tmp.unlink(missing_ok=True)
                self._send_bytes(500, f"WRITE_ERROR: {exc}\n".encode("utf-8"))
                return

            st = target.stat()
            self.log_message("SAVED %s (%d bytes, crc=%s)", rel, len(data), actual_crc)
            self._send_bytes(
                200,
                b"OK\n",
                extra_headers={
                    "X-File-Size": str(len(data)),
                    "X-File-Mtime": f"{st.st_mtime:.3f}",
                    "X-File-CRC32": actual_crc,
                },
            )

        def do_DELETE(self) -> None:
            if not self._check_auth():
                return

            parsed = urlparse(self.path)
            qs = parse_qs(parsed.query)
            force = qs.get("force", ["0"])[0] == "1"

            rel = self._parse_file_rel(parsed.path, ALLOWED_DELETE_RE)
            if rel is None:
                self._send_bytes(403, b"DELETE_ONLY_ALLOWS_SAVE_JKR\n")
                return

            if check_process and not force and is_steam_balatro_running():
                self._send_bytes(409, b"MAC_BALATRO_OPEN\n")
                return

            target = save_dir / rel
            if target.is_file():
                backup_existing_file(save_dir, rel)
                target.unlink(missing_ok=True)
                self.log_message("DELETED %s (backup saved)", rel)
            self._send_bytes(200, b"OK\n")

    return SaveSyncHandler


def load_or_create_config(config_path: Path, save_dir: Path | None, port: int | None, token: str | None) -> dict[str, Any]:
    cfg: dict[str, Any] = {}
    if config_path.is_file():
        try:
            cfg = json.loads(config_path.read_text(encoding="utf-8"))
        except Exception:
            cfg = {}

    changed = False
    if save_dir is not None:
        cfg["save_dir"] = str(save_dir)
        changed = True
    elif "save_dir" not in cfg:
        cfg["save_dir"] = str(DEFAULT_SAVE_DIR)
        changed = True

    if port is not None:
        cfg["port"] = int(port)
        changed = True
    elif "port" not in cfg:
        cfg["port"] = DEFAULT_PORT
        changed = True

    if token is not None:
        cfg["token"] = token
        changed = True
    elif not cfg.get("token"):
        cfg["token"] = secrets.token_urlsafe(24)
        changed = True

    if changed or not config_path.is_file():
        config_path.parent.mkdir(parents=True, exist_ok=True)
        config_path.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
        try:
            os.chmod(config_path, 0o600)
        except OSError:
            pass
    return cfg


def detect_lan_hosts() -> list[str]:
    hosts: list[str] = []
    if sys.platform == "darwin":
        try:
            r = subprocess.run(["scutil", "--get", "LocalHostName"], capture_output=True, text=True, check=False)
            local_name = r.stdout.strip()
            if local_name:
                hosts.append(f"{local_name}.local")
        except Exception:
            pass
        for iface in ("en0", "en1"):
            try:
                r = subprocess.run(["ipconfig", "getifaddr", iface], capture_output=True, text=True, check=False)
                ip = r.stdout.strip()
                if ip and ip not in hosts:
                    hosts.append(ip)
            except Exception:
                pass
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        if ip and ip not in hosts:
            hosts.append(ip)
    except Exception:
        pass
    return hosts


def install_launchagent(script_path: Path, config_path: Path, cfg: dict[str, Any]) -> int:
    LAUNCHAGENT_PLIST.parent.mkdir(parents=True, exist_ok=True)
    LAUNCHAGENT_LOG.parent.mkdir(parents=True, exist_ok=True)

    python_exe = shutil.which("python3") or sys.executable
    plist_data = {
        "Label": LAUNCHAGENT_LABEL,
        "ProgramArguments": [
            python_exe,
            str(script_path.resolve()),
            "--config",
            str(config_path.resolve()),
        ],
        "RunAtLoad": True,
        "KeepAlive": True,
        "StandardOutPath": str(LAUNCHAGENT_LOG),
        "StandardErrorPath": str(LAUNCHAGENT_LOG),
        "ProcessType": "Background",
    }
    LAUNCHAGENT_PLIST.write_bytes(plistlib.dumps(plist_data))

    uid = str(os.getuid())
    domain = f"gui/{uid}"
    subprocess.run(["launchctl", "bootout", f"{domain}/{LAUNCHAGENT_LABEL}"], capture_output=True, check=False)
    res = subprocess.run(["launchctl", "bootstrap", domain, str(LAUNCHAGENT_PLIST)], capture_output=True, text=True, check=False)
    if res.returncode != 0:
        # Fallback for older macOS
        res2 = subprocess.run(["launchctl", "load", "-w", str(LAUNCHAGENT_PLIST)], capture_output=True, text=True, check=False)
        if res2.returncode != 0:
            print(f"ERROR: Failed to load LaunchAgent: {res.stderr or res2.stderr}", file=sys.stderr)
            return 1

    # Wait briefly and verify /health
    port = int(cfg["port"])
    ok = False
    for _ in range(20):
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{port}/health", timeout=1.0) as resp:
                if resp.status == 200:
                    ok = True
                    break
        except Exception:
            time.sleep(0.15)

    hosts = detect_lan_hosts()
    print(f"LaunchAgent installed: {LAUNCHAGENT_PLIST}")
    print(f"Config:                {config_path}")
    print(f"Save dir:              {cfg['save_dir']}")
    print(f"Listening port:        {port} (health={'OK' if ok else 'PENDING'})")
    print(f"LAN hosts:             {','.join(hosts) if hosts else '(unknown)'}")
    print(f"Log file:              {LAUNCHAGENT_LOG}")
    return 0 if ok else 1


def uninstall_launchagent() -> int:
    uid = str(os.getuid())
    subprocess.run(["launchctl", "bootout", f"gui/{uid}/{LAUNCHAGENT_LABEL}"], capture_output=True, check=False)
    if LAUNCHAGENT_PLIST.exists():
        LAUNCHAGENT_PLIST.unlink()
        print(f"Removed {LAUNCHAGENT_PLIST}")
    else:
        print(f"Not installed ({LAUNCHAGENT_PLIST})")
    return 0


def show_status(config_path: Path) -> int:
    if not config_path.is_file():
        print(f"Not configured ({config_path} does not exist)")
        return 1
    cfg = json.loads(config_path.read_text(encoding="utf-8"))
    port = int(cfg.get("port", DEFAULT_PORT))
    print(f"Config:   {config_path}")
    print(f"Save dir: {cfg.get('save_dir')}")
    print(f"Port:     {port}")
    print(f"Hosts:    {','.join(detect_lan_hosts())}")
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{port}/health", timeout=1.5) as resp:
            print(f"Health:   HTTP {resp.status} {resp.read().decode('utf-8', 'replace').strip()}")
            return 0
    except Exception as exc:
        print(f"Health:   OFFLINE ({exc})")
        return 1


def main() -> int:
    ap = argparse.ArgumentParser(description="Balatro Advisor two-way LAN save sync server")
    ap.add_argument("--config", default=str(DEFAULT_CONFIG_PATH), help="Config JSON path")
    ap.add_argument("--save-dir", help="Balatro save directory (default: ~/Library/Application Support/Balatro)")
    ap.add_argument("--host", default="0.0.0.0", help="Bind address (default: 0.0.0.0)")
    ap.add_argument("--port", type=int, help=f"Listen port (default: {DEFAULT_PORT})")
    ap.add_argument("--token", help="Shared auth token (overrides config)")
    ap.add_argument("--no-process-check", action="store_true", help="Allow writes even while Balatro.app is running")
    ap.add_argument("--init-config", action="store_true", help="Initialize config/token and exit")
    ap.add_argument("--install-launchagent", action="store_true", help="Install & start macOS background LaunchAgent")
    ap.add_argument("--uninstall-launchagent", action="store_true", help="Stop & remove macOS LaunchAgent")
    ap.add_argument("--status", action="store_true", help="Check running server status")
    args = ap.parse_args()

    config_path = Path(args.config).expanduser()
    if args.uninstall_launchagent:
        return uninstall_launchagent()
    if args.status:
        return show_status(config_path)

    save_dir_arg = Path(args.save_dir).expanduser().resolve() if args.save_dir else None
    cfg = load_or_create_config(config_path, save_dir_arg, args.port, args.token)

    if args.init_config:
        print(json.dumps({"config": str(config_path), "save_dir": cfg["save_dir"], "port": cfg["port"], "hosts": detect_lan_hosts()}, indent=2))
        return 0

    if args.install_launchagent:
        return install_launchagent(Path(__file__), config_path, cfg)

    save_dir = Path(cfg["save_dir"]).expanduser().resolve()
    save_dir.mkdir(parents=True, exist_ok=True)
    port = int(cfg["port"])
    token = str(cfg.get("token", ""))

    handler_cls = make_handler(save_dir, token, check_process=not args.no_process_check)
    ThreadingHTTPServer.allow_reuse_address = True
    server = ThreadingHTTPServer((args.host, port), handler_cls)
    hosts = detect_lan_hosts()
    print(f"Balatro Advisor Save Sync Server listening on {args.host}:{port}")
    print(f"Save directory: {save_dir}")
    print(f"LAN addresses:  {', '.join(f'http://{h}:{port}' for h in hosts)}")
    sys.stdout.flush()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nShutting down save sync server.")
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
