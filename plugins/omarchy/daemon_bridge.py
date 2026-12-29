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
import urllib.error
import urllib.parse
import urllib.request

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


def unix_request(socket_path: str, method: str, path: str, body_bytes: bytes = b"", timeout=REQUEST_TIMEOUT_SEC):
    conn = UnixHTTPConnection(socket_path, timeout=timeout)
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
        "ufw_blocked_port": check_ufw_blocked_port(status_data),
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
    # Large LAN blob downloads / writes / batch pushes can exceed the default 10s RPC timeout.
    long_op = any(
        path.endswith(suffix)
        for suffix in ("/download", "/write", "/save", "/push-batch")
    )
    timeout = None if long_op else REQUEST_TIMEOUT_SEC
    try:
        code, body, err = unix_request(socket_path, method, path, body_bytes, timeout=timeout)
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


def _parse_listen_port(addr: str) -> int:
    s = str(addr or "").strip()
    if not s:
        return 0
    if ":" in s:
        s = s.rsplit(":", 1)[1]
    try:
        p = int(s)
        return p if 1 <= p <= 65535 else 0
    except ValueError:
        return 0


def _port_spec_matches(spec: str, port: int) -> bool:
    for part in spec.split(","):
        part = part.strip()
        if not part:
            continue
        if ":" in part:
            lo_s, hi_s = part.split(":", 1)
            try:
                if int(lo_s) <= port <= int(hi_s):
                    return True
            except ValueError:
                pass
        else:
            try:
                if int(part) == port:
                    return True
            except ValueError:
                pass
    return False


def _ufw_rules_allow_tcp_port(path: str, port: int) -> bool:
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            content = f.read()
    except OSError:
        return False
    for line in content.splitlines():
        fields = line.strip().split()
        if len(fields) < 4 or fields[0] != "-A" or not fields[1].endswith("user-input"):
            continue
        proto = ""
        target = ""
        matched = False
        i = 2
        while i < len(fields):
            tok = fields[i]
            if tok == "-p" and i + 1 < len(fields):
                proto = fields[i + 1]
                i += 2
            elif tok == "-j" and i + 1 < len(fields):
                target = fields[i + 1]
                i += 2
            elif tok in ("--dport", "--dports") and i + 1 < len(fields):
                if _port_spec_matches(fields[i + 1], port):
                    matched = True
                i += 2
            else:
                i += 1
        if target == "ACCEPT" and matched and proto in ("tcp", "", "all"):
            return True
    return False


def check_ufw_port(port: int) -> bool:
    """Return True if UFW is enabled and TCP port is NOT allowed."""
    if port <= 0:
        return False
    try:
        with open("/etc/ufw/ufw.conf", "r", encoding="utf-8", errors="replace") as f:
            enabled = any(
                line.strip() in ("ENABLED=yes", 'ENABLED="yes"')
                for line in f
            )
    except OSError:
        return False
    if not enabled:
        return False
    if not os.path.isfile("/etc/ufw/user.rules"):
        return False
    if _ufw_rules_allow_tcp_port("/etc/ufw/user.rules", port):
        return False
    if _ufw_rules_allow_tcp_port("/etc/ufw/user6.rules", port):
        return False
    return True


def check_ufw_blocked_port(status_data) -> int:
    if not isinstance(status_data, dict):
        return 0
    if not status_data.get("paired") or not status_data.get("direct_ready"):
        return 0
    addr = status_data.get("direct_addr") or status_data.get("listen_addr") or ""
    port = _parse_listen_port(addr)
    return port if check_ufw_port(port) else 0


def cmd_ufw_check(args):
    port = _parse_listen_port(args[0]) if args else 47890
    blocked = port if check_ufw_port(port) else 0
    emit({"blocked_port": blocked})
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


def cmd_test_relay():
    line = sys.stdin.buffer.readline(MAX_RESPONSE_BYTES).strip()
    if not line:
        emit({"ok": False, "status": 0, "error": "missing_payload"})
        return 0
    try:
        req_data = json.loads(line.decode("utf-8"))
    except Exception:
        emit({"ok": False, "status": 0, "error": "invalid_json"})
        return 0

    raw_url = str(req_data.get("url", "") or "").strip().rstrip("/")
    token = str(req_data.get("token", "") or "").strip()
    if not raw_url:
        emit({"ok": False, "status": 0, "error": "empty_url"})
        return 0

    parsed = urllib.parse.urlparse(raw_url)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        emit({"ok": False, "status": 0, "error": "invalid_url"})
        return 0

    target = raw_url + "/healthz"
    headers = {"Accept": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"

    t0 = time.monotonic()
    try:
        req = urllib.request.Request(target, headers=headers, method="GET")
        with urllib.request.urlopen(req, timeout=5.0) as resp:
            latency_ms = max(1, int((time.monotonic() - t0) * 1000))
            ok = 200 <= resp.status < 300
            emit({"ok": ok, "status": resp.status, "latency_ms": latency_ms, "error": "" if ok else f"HTTP {resp.status}"})
            return 0
    except urllib.error.HTTPError as exc:
        latency_ms = max(1, int((time.monotonic() - t0) * 1000))
        emit({"ok": False, "status": exc.code, "latency_ms": latency_ms, "error": f"HTTP {exc.code}"})
        return 0
    except Exception as exc:
        emit({"ok": False, "status": 0, "latency_ms": 0, "error": str(exc) or "unreachable"})
        return 0


def _git_output(cwd: str, args: list, timeout: float = 1.5):
    try:
        proc = subprocess.run(
            ["git", "-C", cwd] + args,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=timeout,
            check=False,
        )
        if proc.returncode != 0:
            return None
        return proc.stdout.decode("utf-8", errors="replace").strip()
    except Exception:
        return None


def cmd_dev_info():
    config_home = os.environ.get("XDG_CONFIG_HOME", "").strip()
    if not config_home:
        config_home = os.path.join(os.path.expanduser("~"), ".config")
    installed_dir = os.path.join(config_home, "omarchy", "plugins", "airclipboard")
    script_dir = os.path.dirname(os.path.abspath(__file__))

    linked = os.path.islink(installed_dir)
    if linked:
        real_dir = os.path.realpath(installed_dir)
    else:
        real_dir = os.path.realpath(script_dir)

    managed_marker = os.path.join(real_dir, ".airclipboard-managed")
    in_git = _git_output(real_dir, ["rev-parse", "--is-inside-work-tree"]) == "true"
    plugin_dev = linked or os.path.islink(script_dir) or (in_git and not os.path.exists(managed_marker))

    branch = ""
    commit = ""
    tag = ""
    dirty = False
    if plugin_dev and in_git:
        branch = _git_output(real_dir, ["rev-parse", "--abbrev-ref", "HEAD"]) or ""
        commit = _git_output(real_dir, ["rev-parse", "--short", "HEAD"]) or ""
        tag = _git_output(real_dir, ["describe", "--tags", "--exact-match", "HEAD"]) or ""
        porcelain = _git_output(real_dir, ["status", "--porcelain"])
        dirty = bool(porcelain)

    plugin_version = ""
    for candidate in (managed_marker, os.path.join(real_dir, "manifest.json")):
        if os.path.isfile(candidate):
            try:
                with open(candidate, "r", encoding="utf-8") as fh:
                    meta = json.load(fh)
                v = str(meta.get("version") or "").strip()
                if v:
                    plugin_version = v
                    break
            except Exception:
                pass

    emit({
        "plugin_dev": plugin_dev,
        "linked": linked,
        "branch": branch,
        "commit": commit,
        "tag": tag,
        "dirty": dirty,
        "plugin_version": plugin_version,
        "target": real_dir if plugin_dev else "",
    })
    return 0


def main():
    signal.signal(signal.SIGTERM, _handle_signal)
    signal.signal(signal.SIGINT, _handle_signal)

    if len(sys.argv) < 2:
        sys.stderr.write("usage: daemon_bridge.py <watch|call|copy|ufw-check|test-relay|dev-info>\n")
        return 2
    sub = sys.argv[1]
    if sub == "watch":
        cmd_watch()
        return 0
    if sub == "call":
        return cmd_call(sys.argv[2:])
    if sub == "copy":
        return cmd_copy()
    if sub == "ufw-check":
        return cmd_ufw_check(sys.argv[2:])
    if sub == "test-relay":
        return cmd_test_relay()
    if sub == "dev-info":
        return cmd_dev_info()
    sys.stderr.write(f"unknown subcommand: {sub}\n")
    return 2


if __name__ == "__main__":
    sys.exit(main())
