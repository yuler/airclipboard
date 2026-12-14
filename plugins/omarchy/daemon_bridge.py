#!/usr/bin/env python3
"""Unix-socket HTTP + SSE bridge for the AirClipboard Omarchy Shell plugin.

Subcommands:
  watch
      Maintain a connection to the local airclipboard daemon Unix socket,
      emit single-line JSON messages on stdout:
        {"kind": "state", "connected": true, "status": ..., "recent": [...], "guests": [...]}
        {"kind": "state", "connected": false, "error": "..."}
        {"kind": "event", "event": {...}}
      Automatically reconnects with backoff when the daemon restarts or starts later.

  call METHOD PATH [--stdin]
      Perform a single HTTP request against the daemon Unix socket and print:
        {"ok": true, "status": 200, "body": ...}
      or on failure:
        {"ok": false, "status": ..., "error": "..."}
"""

import http.client
import json
import os
import signal
import socket
import subprocess
import sys
import time

MAX_RESPONSE_BYTES = 512 * 1024  # 512 KiB safety cap
REQUEST_TIMEOUT_SEC = 10.0
SSE_READ_TIMEOUT_SEC = 60.0

_running = True


def _handle_signal(signum, frame):
    global _running
    _running = False
    sys.exit(0)


def resolve_socket_path() -> str:
    env_sock = os.environ.get("AIRCLIPBOARD_SOCKET", "").strip()
    if env_sock:
        return env_sock
    state_home = os.environ.get("XDG_STATE_HOME", "").strip()
    if not state_home:
        state_home = os.path.join(os.path.expanduser("~"), ".local", "state")
    return os.path.join(state_home, "airclipboard", "daemon.sock")


class UnixHTTPConnection(http.client.HTTPConnection):
    def __init__(self, socket_path: str, timeout: float = REQUEST_TIMEOUT_SEC):
        super().__init__("localhost", timeout=timeout)
        self._socket_path = socket_path

    def connect(self):
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        sock.settimeout(self.timeout)
        sock.connect(self._socket_path)
        self.sock = sock


def unix_request(socket_path: str, method: str, path: str, body_bytes: bytes = b""):
    conn = UnixHTTPConnection(socket_path, timeout=REQUEST_TIMEOUT_SEC)
    try:
        headers = {"Accept": "application/json"}
        if body_bytes:
            headers["Content-Type"] = "application/json"
            headers["Content-Length"] = str(len(body_bytes))
        conn.request(method, path, body=body_bytes if body_bytes else None, headers=headers)
        resp = conn.getresponse()
        raw = resp.read(MAX_RESPONSE_BYTES + 1)
        if len(raw) > MAX_RESPONSE_BYTES:
            return resp.status, None, "response too large"
        text = raw.decode("utf-8", errors="replace").strip()
        if resp.status == 204 or not text:
            return resp.status, None, ""
        try:
            return resp.status, json.loads(text), ""
        except json.JSONDecodeError:
            return resp.status, None, text
    finally:
        conn.close()


def emit(obj: dict):
    sys.stdout.write(json.dumps(obj, ensure_ascii=False, separators=(",", ":")) + "\n")
    sys.stdout.flush()


def fetch_snapshot(socket_path: str):
    code, status_data, err = unix_request(socket_path, "GET", "/status")
    if code != 200 or not isinstance(status_data, dict):
        raise RuntimeError(err or f"GET /status returned HTTP {code}")

    recent_data = []
    try:
        r_code, r_body, _ = unix_request(socket_path, "GET", "/recent")
        if r_code == 200 and isinstance(r_body, list):
            recent_data = r_body[:20]
    except Exception:
        pass

    guest_data = []
    try:
        g_code, g_body, _ = unix_request(socket_path, "GET", "/guest")
        if g_code == 200 and isinstance(g_body, list):
            guest_data = g_body[:10]
    except Exception:
        pass

    return {
        "kind": "state",
        "connected": True,
        "status": status_data,
        "recent": recent_data,
        "guests": guest_data,
    }


def stream_events(socket_path: str):
    conn = UnixHTTPConnection(socket_path, timeout=None)
    try:
        conn.request("GET", "/events", headers={"Accept": "text/event-stream"})
        resp = conn.getresponse()
        if resp.status != 200:
            raise RuntimeError(f"GET /events returned HTTP {resp.status}")

        fp = resp.fp
        while _running:
            line_bytes = fp.readline(MAX_RESPONSE_BYTES)
            if not line_bytes:
                break
            line = line_bytes.decode("utf-8", errors="replace").strip()
            if not line or line.startswith(":"):
                continue
            if line.startswith("data:"):
                payload_str = line[5:].strip()
                if not payload_str:
                    continue
                try:
                    ev = json.loads(payload_str)
                except json.JSONDecodeError:
                    continue
                if isinstance(ev, dict):
                    emit({"kind": "event", "event": ev})
                    try:
                        emit(fetch_snapshot(socket_path))
                    except Exception:
                        break
    finally:
        conn.close()


def cmd_watch():
    socket_path = resolve_socket_path()
    last_error = None
    was_connected = None
    backoff = 1.0

    while _running:
        try:
            snap = fetch_snapshot(socket_path)
            emit(snap)
            was_connected = True
            last_error = None
            backoff = 1.0
            stream_events(socket_path)
        except FileNotFoundError:
            err = "daemon_not_running"
            if was_connected is not False or last_error != err:
                emit({"kind": "state", "connected": False, "error": err})
                was_connected = False
                last_error = err
            time.sleep(backoff)
            backoff = min(backoff * 1.5, 4.0)
        except (ConnectionRefusedError, BrokenPipeError, ConnectionResetError, OSError) as exc:
            err = "daemon_not_running"
            if was_connected is not False or last_error != err:
                emit({"kind": "state", "connected": False, "error": err, "detail": str(exc)})
                was_connected = False
                last_error = err
            time.sleep(backoff)
            backoff = min(backoff * 1.5, 4.0)
        except Exception as exc:
            err = str(exc) or "unknown_error"
            if was_connected is not False or last_error != err:
                emit({"kind": "state", "connected": False, "error": err})
                was_connected = False
                last_error = err
            time.sleep(backoff)
            backoff = min(backoff * 1.5, 4.0)


def cmd_call(args):
    if len(args) < 2:
        emit({"ok": False, "status": 0, "error": "usage: call METHOD PATH [--stdin]"})
        return 1
    method = args[0].upper()
    path = args[1]
    use_stdin = "--stdin" in args[2:]

    if not path.startswith("/"):
        emit({"ok": False, "status": 0, "error": "path must start with /"})
        return 1

    body_bytes = b""
    if use_stdin:
        body_bytes = sys.stdin.buffer.readline(MAX_RESPONSE_BYTES).strip()

    socket_path = resolve_socket_path()
    try:
        code, body, err = unix_request(socket_path, method, path, body_bytes)
        if 200 <= code < 300:
            emit({"ok": True, "status": code, "body": body})
            return 0
        emit({"ok": False, "status": code, "error": err or f"HTTP {code}"})
        return 0
    except FileNotFoundError:
        emit({"ok": False, "status": 0, "error": "daemon_not_running"})
        return 0
    except OSError as exc:
        emit({"ok": False, "status": 0, "error": str(exc)})
        return 0


def cmd_copy():
    line = sys.stdin.buffer.readline(MAX_RESPONSE_BYTES).strip()
    if not line:
        return 1
    try:
        text = json.loads(line.decode("utf-8"))
    except Exception:
        return 1
    if not isinstance(text, str):
        return 1
    try:
        subprocess.run(["wl-copy"], input=text.encode("utf-8"), check=True)
        return 0
    except Exception:
        return 1


def main():
    signal.signal(signal.SIGTERM, _handle_signal)
    signal.signal(signal.SIGINT, _handle_signal)

    if len(sys.argv) < 2:
        sys.stderr.write("usage: daemon_bridge.py <watch|call|copy>\n")
        return 2
    sub = sys.argv[1]
    if sub == "watch":
        cmd_watch()
        return 0
    if sub == "call":
        return cmd_call(sys.argv[2:])
    if sub == "copy":
        return cmd_copy()
    sys.stderr.write(f"unknown subcommand: {sub}\n")
    return 2


if __name__ == "__main__":
    sys.exit(main())
