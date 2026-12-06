#!/usr/bin/env python3
"""Starts the server the way Claude Code starts the plugin's server: through scripts/apple-docs-mcp, with
stdin held open. It checks four starts:

1. A first start, with an empty plugin data folder. The launcher's stand-in must answer initialize and
   tools/list at once, hold a tool call until the build finishes, and then hand over to the server, which
   must list the same tools.
2. A second start, which must reuse the build.
3. A first start that the client gives up on, as Claude Code does after 30 seconds. The build must finish
   anyway, so that the next start is immediate.
4. A first start the way an agent that reads the Agent Plugins format makes it: the command from mcp.json,
   run in the plugin's folder, with PLUGIN_ROOT and PLUGIN_DATA set. The build must go in that data folder.

Every line on stdout must be JSON-RPC. The tool call it makes is answered without the network.
"""

import json
import os
import select
import signal
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TOOLS = [
    "check_apple_api",
    "list_apple_technologies",
    "list_wwdc_videos",
    "read_apple_doc",
    "read_wwdc_video",
    "search_apple_docs",
    "swift_evolution",
]
INITIALIZE = {"jsonrpc": "2.0", "id": 1, "method": "initialize",
              "params": {"protocolVersion": "2025-06-18", "capabilities": {},
                         "clientInfo": {"name": "first-start-check", "version": "1"}}}


def start(data_folder, agent_plugins=False):
    if agent_plugins:
        with open(os.path.join(ROOT, "mcp.json"), encoding="utf-8") as file:
            server = json.load(file)["mcpServers"]["apple-developer-docs"]
        command = [server["command"]] + server.get("args", [])
        env = {name: value for name, value in os.environ.items() if not name.startswith("CLAUDE_PLUGIN_")}
        env.update(PLUGIN_ROOT=ROOT, PLUGIN_DATA=data_folder)
    else:
        command = ["bash", os.path.join(ROOT, "scripts", "apple-docs-mcp")]
        env = dict(os.environ, CLAUDE_PLUGIN_ROOT=ROOT, CLAUDE_PLUGIN_DATA=data_folder)
    return subprocess.Popen(
        command, cwd=ROOT,  # the Agent Plugins format runs a server in the plugin's folder
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env, text=True, bufsize=1,
        start_new_session=True)  # its own process group, so the check can stop it the way a client might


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


def connect(server):
    """Initializes and lists tools; both must be answered at once, built or not."""
    began = time.monotonic()
    send(server, INITIALIZE)
    initialized = receive(server, 10)
    if initialized.get("id") != 1 or initialized["result"]["serverInfo"]["name"] != "apple-docs-mcp":
        sys.exit(f"Unexpected initialize reply: {initialized}")
    send(server, {"jsonrpc": "2.0", "method": "notifications/initialized"})
    send(server, {"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
    tools = receive(server, 10)["result"]["tools"]
    if sorted(tool["name"] for tool in tools) != TOOLS:
        sys.exit(f"Unexpected tools: {[tool['name'] for tool in tools]}")
    return began, time.monotonic() - began, tools


def session(data_folder, agent_plugins=False):
    server = start(data_folder, agent_plugins)
    began, connected, tools = connect(server)
    # search_apple_docs refuses an empty query before it fetches anything.
    send(server, {"jsonrpc": "2.0", "id": 3, "method": "tools/call",
                  "params": {"name": "search_apple_docs", "arguments": {}}})
    called = receive(server, 900)
    answered = time.monotonic() - began
    result = called.get("result") or {}
    if called.get("id") != 3 or result.get("isError") is not True or "query is required" not in result["content"][0]["text"]:
        sys.exit(f"Unexpected tool call reply: {called}")
    # By now the server itself answers, and it must list what the stand-in listed.
    send(server, {"jsonrpc": "2.0", "id": 4, "method": "tools/list"})
    if receive(server, 30)["result"]["tools"] != tools:
        sys.exit("The server lists different tools from the stand-in; regenerate scripts/server-description.json.")
    server.stdin.close()
    rest = server.stdout.read()
    if rest.strip():
        sys.exit(f"Unexpected output after the last reply: {rest[:200]!r}")
    if server.wait(timeout=30) != 0:
        sys.exit(f"The server exited with status {server.returncode}.")
    return connected, answered


def abandoned_start(data_folder):
    server = start(data_folder)
    connect(server)
    os.killpg(server.pid, signal.SIGTERM)  # as a client does when it stops waiting
    server.wait(timeout=30)
    stamp = os.path.join(data_folder, "build", "built-from")
    deadline = time.monotonic() + 900
    while not os.path.exists(stamp):
        if time.monotonic() > deadline:
            sys.exit("The build didn't finish after the client stopped the server.")
        time.sleep(1)
    connected, answered = session(data_folder)
    if answered > 10:
        sys.exit(f"The start after the abandoned one took {answered:.1f} s to answer a tool call.")


with tempfile.TemporaryDirectory() as data_folder:
    connected, answered = session(data_folder)
    print(f"First start: connected after {connected:.1f} s; the first tool call, which waited for the build, "
          f"was answered after {answered:.1f} s.")
    connected, answered = session(data_folder)
    print(f"Second start: connected after {connected:.1f} s; tool call answered after {answered:.1f} s.")
with tempfile.TemporaryDirectory() as data_folder:
    abandoned_start(data_folder)
    print("A first start that the client stopped still finished its build, and the next start was immediate.")
with tempfile.TemporaryDirectory() as data_folder:
    connected, answered = session(data_folder, agent_plugins=True)
    if not os.path.exists(os.path.join(data_folder, "build", "built-from")):
        sys.exit("A start through mcp.json didn't build in the PLUGIN_DATA folder.")
    print(f"A start through mcp.json: connected after {connected:.1f} s; tool call answered after {answered:.1f} s.")
print("The plugin's server starts at once, answers, and writes only JSON-RPC to stdout.")
