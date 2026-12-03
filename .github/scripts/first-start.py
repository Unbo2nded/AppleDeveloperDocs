#!/usr/bin/env python3
"""Starts the server the way Claude Code starts the plugin's server: through scripts/apple-docs-mcp, with an
empty plugin data folder and stdin held open. Checks that the first start builds the server, that it answers
initialize and tools/list, that everything it writes to stdout is JSON-RPC, and that a second start reuses
the build. It doesn't call the tools, so it never reaches the network."""

import json
import os
import select
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TOOLS = [
    "list_apple_technologies",
    "list_wwdc_videos",
    "read_apple_doc",
    "read_wwdc_video",
    "search_apple_docs",
    "swift_evolution",
]


def start(data_folder):
    env = dict(os.environ, CLAUDE_PLUGIN_ROOT=ROOT, CLAUDE_PLUGIN_DATA=data_folder)
    return subprocess.Popen(
        ["bash", os.path.join(ROOT, "scripts", "apple-docs-mcp")],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        env=env,
        text=True,
        bufsize=1,
    )


def send(server, message):
    server.stdin.write(json.dumps(message) + "\n")
    server.stdin.flush()


def receive(server, seconds):
    ready, _, _ = select.select([server.stdout], [], [], seconds)
    if not ready:
        sys.exit(f"No reply within {seconds} s.")
    line = server.stdout.readline()
    if not line:
        sys.exit("The server closed stdout.")
    try:
        return json.loads(line)
    except json.JSONDecodeError:
        sys.exit(f"Not JSON on stdout: {line[:200]!r}")


def session(data_folder, first_reply_within):
    server = start(data_folder)
    began = time.monotonic()
    send(server, {"jsonrpc": "2.0", "id": 1, "method": "initialize",
                  "params": {"protocolVersion": "2025-06-18", "capabilities": {},
                             "clientInfo": {"name": "first-start-check", "version": "1"}}})
    initialized = receive(server, first_reply_within)
    seconds = time.monotonic() - began
    if initialized.get("id") != 1 or initialized["result"]["serverInfo"]["name"] != "apple-docs-mcp":
        sys.exit(f"Unexpected initialize reply: {initialized}")
    send(server, {"jsonrpc": "2.0", "method": "notifications/initialized"})
    send(server, {"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
    listed = receive(server, 30)
    names = sorted(tool["name"] for tool in listed["result"]["tools"])
    if names != TOOLS:
        sys.exit(f"Unexpected tools: {names}")
    server.stdin.close()
    # Nothing more may reach stdout before the server exits.
    rest = server.stdout.read()
    if rest.strip():
        sys.exit(f"Unexpected output after the last reply: {rest[:200]!r}")
    if server.wait(timeout=30) != 0:
        sys.exit(f"The server exited with status {server.returncode}.")
    return seconds


with tempfile.TemporaryDirectory() as data_folder:
    first = session(data_folder, first_reply_within=900)
    print(f"First start, including the build: initialize answered after {first:.1f} s.")
    second = session(data_folder, first_reply_within=30)
    print(f"Second start, reusing the build: initialize answered after {second:.1f} s.")
print("The plugin's server starts, answers and writes only JSON-RPC to stdout.")
