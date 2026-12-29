#!/usr/bin/env python3
"""File/video clipboard capture, metadata extraction, and Downloads helper for Omarchy plugin."""

import base64
import json
import mimetypes
import os
import shutil
import subprocess
import sys
import tempfile
import urllib.parse

MAX_THUMBNAIL_BYTES = 32 * 1024
MAX_BATCH_FILES = 20

VIDEO_EXTENSIONS = {
    ".mp4", ".mov", ".m4v", ".mkv", ".webm", ".avi", ".wmv", ".flv", ".mpeg", ".mpg", ".3gp",
}


def _guess_mime(path: str) -> str:
    mime, _ = mimetypes.guess_type(path)
    if mime:
        return mime
    ext = os.path.splitext(path)[1].lower()
    if ext in VIDEO_EXTENSIONS:
        return "video/mp4"
    return "application/octet-stream"


def _is_video(mime: str, path: str) -> bool:
    if mime.lower().startswith("video/"):
        return True
    return os.path.splitext(path)[1].lower() in VIDEO_EXTENSIONS


def _probe_video_meta(path: str) -> dict:
    meta = {}
    if not shutil.which("ffprobe"):
        return meta
    try:
        proc = subprocess.run(
            [
                "ffprobe",
                "-v", "error",
                "-select_streams", "v:0",
                "-show_entries", "stream=width,height:format=duration",
                "-of", "json",
                path,
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=5.0,
            check=False,
        )
        if proc.returncode != 0:
            return meta
        parsed = json.loads(proc.stdout.decode("utf-8", errors="replace"))
        streams = parsed.get("streams") or []
        if streams:
            w = int(streams[0].get("width") or 0)
            h = int(streams[0].get("height") or 0)
            if w > 0 and h > 0:
                meta["width"] = w
                meta["height"] = h
        fmt = parsed.get("format") or {}
        dur_raw = fmt.get("duration")
        if dur_raw is not None:
            dur = float(dur_raw)
            if dur > 0:
                meta["duration"] = round(dur, 2)
    except Exception:
        pass
    return meta


def _extract_video_thumbnail_b64(path: str, duration: float = 0.0) -> str:
    tmp_fd, tmp_path = tempfile.mkstemp(prefix="ac-vthumb-", suffix=".jpg")
    os.close(tmp_fd)
    try:
        generated = False
        if shutil.which("ffmpegthumbnailer"):
            proc = subprocess.run(
                ["ffmpegthumbnailer", "-i", path, "-o", tmp_path, "-s", "320", "-q", "6"],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=6.0,
                check=False,
            )
            generated = proc.returncode == 0 and os.path.isfile(tmp_path) and os.path.getsize(tmp_path) > 0

        if not generated and shutil.which("ffmpeg"):
            seek = min(1.0, duration * 0.1) if duration > 0.2 else 0.0
            for q in ("8", "14", "20"):
                cmd = [
                    "ffmpeg", "-y", "-v", "error",
                    "-ss", f"{seek:.2f}",
                    "-i", path,
                    "-vframes", "1",
                    "-vf", "scale='min(320,iw)':'min(320,ih)':force_original_aspect_ratio=decrease",
                    "-q:v", q,
                    tmp_path,
                ]
                proc = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=8.0, check=False)
                if proc.returncode == 0 and os.path.isfile(tmp_path):
                    sz = os.path.getsize(tmp_path)
                    if 0 < sz <= MAX_THUMBNAIL_BYTES:
                        generated = True
                        break

        if generated and os.path.isfile(tmp_path):
            with open(tmp_path, "rb") as fh:
                raw = fh.read()
            if 0 < len(raw) <= MAX_THUMBNAIL_BYTES:
                return base64.b64encode(raw).decode("ascii")
    except Exception:
        pass
    finally:
        try:
            os.remove(tmp_path)
        except OSError:
            pass
    return ""


def _parse_uri_list(raw: str) -> list:
    paths = []
    seen = set()
    for line in raw.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parsed = urllib.parse.urlparse(line)
        if parsed.scheme != "file":
            continue
        p = urllib.parse.unquote(parsed.path)
        if not p or p in seen:
            continue
        if os.path.isfile(p):
            seen.add(p)
            paths.append(p)
    return paths[:MAX_BATCH_FILES]


def cmd_capture_uri_list() -> int:
    raw = sys.stdin.read()
    paths = _parse_uri_list(raw)
    if not paths:
        return 0

    for p in paths:
        try:
            size = os.path.getsize(p)
        except OSError:
            continue
        if size <= 0:
            continue
        mime = _guess_mime(p)
        entry = {
            "type": "file",
            "path": p,
            "filename": os.path.basename(p),
            "mime": mime,
            "byte_size": size,
        }
        if _is_video(mime, p):
            meta = _probe_video_meta(p)
            if "width" in meta:
                entry["width"] = meta["width"]
            if "height" in meta:
                entry["height"] = meta["height"]
            if "duration" in meta:
                entry["duration"] = meta["duration"]
            thumb = _extract_video_thumbnail_b64(p, float(meta.get("duration", 0.0)))
            if thumb:
                entry["thumbnail"] = thumb
        sys.stdout.write(json.dumps(entry, ensure_ascii=False, separators=(",", ":")) + "\n")
    sys.stdout.flush()
    return 0


def cmd_write_uri_list() -> int:
    line = sys.stdin.read().strip()
    if not line:
        return 1
    try:
        payload = json.loads(line)
    except Exception:
        return 1
    paths = payload.get("paths") if isinstance(payload, dict) else payload
    if not isinstance(paths, list) or not paths:
        return 1
    uri_lines = []
    for p in paths:
        s = str(p or "").strip()
        if s:
            uri_lines.append("file://" + urllib.parse.quote(os.path.abspath(s), safe="/"))
    if not uri_lines:
        return 1
    body = ("\r\n".join(uri_lines) + "\r\n").encode("utf-8")
    try:
        subprocess.run(["wl-copy", "--type", "text/uri-list"], input=body, check=True)
        return 0
    except Exception:
        return 1


def _unique_dest(directory: str, filename: str) -> str:
    safe = os.path.basename(filename.replace("\\", "/")).strip() or "file.bin"
    candidate = os.path.join(directory, safe)
    if not os.path.exists(candidate):
        return candidate
    stem, ext = os.path.splitext(safe)
    for idx in range(1, 1000):
        cand = os.path.join(directory, f"{stem} ({idx}){ext}")
        if not os.path.exists(cand):
            return cand
    return candidate


def cmd_save_downloads(args: list) -> int:
    if not args:
        sys.stdout.write(json.dumps({"ok": False, "error": "missing source path"}) + "\n")
        return 1
    src = args[0]
    preferred = args[1] if len(args) > 1 and args[1] else os.path.basename(src)
    if not os.path.isfile(src):
        sys.stdout.write(json.dumps({"ok": False, "error": "file not found"}) + "\n")
        return 0
    downloads = os.path.join(os.path.expanduser("~"), "Downloads")
    try:
        os.makedirs(downloads, exist_ok=True)
        dest = _unique_dest(downloads, preferred)
        shutil.copy2(src, dest)
        sys.stdout.write(json.dumps({"ok": True, "path": dest}, ensure_ascii=False) + "\n")
        return 0
    except Exception as exc:
        sys.stdout.write(json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False) + "\n")
        return 0


def main() -> int:
    if len(sys.argv) < 2:
        return 2
    sub = sys.argv[1]
    if sub == "capture-uri-list":
        return cmd_capture_uri_list()
    if sub == "write-uri-list":
        return cmd_write_uri_list()
    if sub == "save-downloads":
        return cmd_save_downloads(sys.argv[2:])
    return 2


if __name__ == "__main__":
    sys.exit(main())
