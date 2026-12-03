#!/usr/bin/env python3
"""Stands in for the server while the plugin builds it, on the first start after an install or update.

The build can take longer than the 30 seconds Claude Code waits for a server to start. So this starts the
build and answers Claude Code meanwhile: initialize, ping and tools/list come from server-description.json,
which the server's tests keep identical to what the server itself says, and every other request is held.
When the build finishes, the held requests go to the new server, and this process replaces itself with the
server, which goes on reading the same stdin. stdin is read a byte at a time, so nothing meant for the server
is read ahead of it.

The build runs in its own session and writes its own log and stamp, so it finishes even if Claude Code
stops this process.

Usage: serve-while-building.py ROOT SCRATCH BINARY STAMP STAMP_FILE (scripts/apple-docs-mcp passes these).
"""

import json
import os
import select
import subprocess
import sys
import time

root, scratch, binary, stamp, stamp_file = sys.argv[1:6]
log_path = os.path.join(scratch, "build.log")

with open(os.path.join(root, "scripts", "server-description.json"), encoding="utf-8") as file:
    description = json.load(file)


def write_all(data):
    view = memoryview(data)
    while view:
        view = view[os.write(1, view):]


def send(message):
    write_all((json.dumps(message, separators=(",", ":")) + "\n").encode())


def read_line():
    """The next line of stdin, without reading past it; None once stdin closes."""
    line = bytearray()
    while True:
        byte = os.read(0, 1)
        if not byte:
            return None
        if byte == b"\n":
            return bytes(line)
        line += byte


def answer(line, unavailable=None):
    """Answers a line the stand-in can answer, and returns False for one the server itself must answer.
    With `unavailable`, the build failed, and requests for the server get that message instead."""
    try:
        message = json.loads(line)
    except ValueError:
        send({"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": "Parse error"}})
        return True
    if not isinstance(message, dict):
        # A batch, which the server answers.
        if unavailable:
            send({"jsonrpc": "2.0", "id": None, "error": {"code": -32603, "message": unavailable}})
        return bool(unavailable)
    request_id = message.get("id")
    method = message.get("method")
    if request_id is None or method is None:
        return True  # notifications, and replies to requests nobody sent, need no answer
    if method == "initialize":
        requested = (message.get("params") or {}).get("protocolVersion")
        result = dict(description["initializeResult"])
        result["protocolVersion"] = (
            requested if requested in description["protocolVersions"] else description["defaultProtocolVersion"])
        send({"jsonrpc": "2.0", "id": request_id, "result": result})
    elif method == "ping":
        send({"jsonrpc": "2.0", "id": request_id, "result": {}})
    elif method == "tools/list":
        send({"jsonrpc": "2.0", "id": request_id, "result": {"tools": description["tools"]}})
    elif unavailable and method == "tools/call":
        send({"jsonrpc": "2.0", "id": request_id,
              "result": {"content": [{"type": "text", "text": unavailable}], "isError": True}})
    elif unavailable:
        send({"jsonrpc": "2.0", "id": request_id, "error": {"code": -32603, "message": unavailable}})
    else:
        return False
    return True


os.makedirs(scratch, exist_ok=True)
# Appended to, not replaced: two first starts at once both build, and neither may wipe the other's log.
with open(log_path, "ab") as log:
    log.write(f"--- build started {time.strftime('%Y-%m-%d %H:%M:%S')} by process {os.getpid()} ---\n".encode())
    log.flush()
    build = subprocess.Popen(
        ["/bin/sh", "-c",
         'swift build -c release --package-path "$1" --scratch-path "$2" --product apple-docs-mcp'
         ' && printf %s "$3" > "$4"',
         "build", root, scratch, stamp, stamp_file],
        stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
os.write(2, ("apple-docs: building the server from source, once per install or update; "
             f"tool calls wait for it. Build log: {log_path}\n").encode())

held = []
while build.poll() is None:
    ready, _, _ = select.select([0], [], [], 0.25)
    if not ready:
        continue
    line = read_line()
    if line is None:
        sys.exit(0)  # Claude Code closed stdin; the build carries on
    if line.strip() and not answer(line):
        held.append(line)

if build.returncode != 0:
    unavailable = (
        f"The apple-docs server couldn't be built (exit status {build.returncode}). It needs Swift 6 or later, "
        f"which comes with Xcode 16 or later. The build log is at {log_path}.")
    os.write(2, f"apple-docs: {unavailable}\n".encode())
    for line in held:
        answer(line, unavailable)
    while True:
        line = read_line()
        if line is None:
            sys.exit(0)
        if line.strip():
            answer(line, unavailable)

if held:
    server = subprocess.Popen([binary], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    output, _ = server.communicate(b"".join(line + b"\n" for line in held))
    write_all(output)
os.execv(binary, [binary])
