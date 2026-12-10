# /// script
# requires-python = ">=3.11"
# dependencies = ["mcp>=1.26,<2"]
# ///

import asyncio
from contextlib import contextmanager
import os
from pathlib import Path
import secrets
import socket
import subprocess
import sys
import tempfile

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent


@contextmanager
def game(godot, project, environment, *user_args):
    log = project / "game.log"
    with log.open("w") as stream:
        process = subprocess.Popen(
            [
                godot,
                "--headless",
                "--path",
                str(project),
                "--script",
                "fixture.gd",
                "--",
                *user_args,
            ],
            env=environment,
            stdout=stream,
            stderr=subprocess.STDOUT,
        )
        try:
            yield process
        except Exception:
            print(log.read_text(), file=sys.stderr)
            raise
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()


async def check(godot, project):
    with socket.socket() as socket_for_port:
        socket_for_port.bind(("127.0.0.1", 0))
        port = str(socket_for_port.getsockname()[1])
    token = secrets.token_hex(32)
    mcp_env = {"DBO_MCP_PORT": port, "DBO_MCP_TOKEN": token}
    game_env = {
        **os.environ,
        **mcp_env,
        "XDG_DATA_HOME": str(project / "data"),
        "XDG_CONFIG_HOME": str(project / "config"),
    }
    params = StdioServerParameters(
        command=sys.executable, args=[str(HERE / "server.py")], env=mcp_env
    )
    async with (
        stdio_client(params) as (read, write),
        ClientSession(read, write) as session,
    ):
        await session.initialize()
        names = {tool.name for tool in (await session.list_tools()).tools}
        assert names == {
            "status",
            "inspect_settings",
            "open_settings",
            "search_settings",
            "close_settings",
        }

        async def call(name, **args):
            reply = await session.call_tool(name, arguments=args)
            assert not reply.isError, reply.content
            return reply.structuredContent

        async def wait_for_entry(process, entry):
            for _ in range(50):
                assert process.poll() is None, (
                    "Godot exited before the bridge was ready"
                )
                status = await call("status")
                if status["loader_ready"]:
                    settings = await call("inspect_settings")
                    if settings.get(f"{entry}_entry", {}).get("visible"):
                        return settings
                await asyncio.sleep(0.1)
            raise AssertionError(
                f"DBO entry never appeared: {entry}. Last bridge status: {status}"
            )

        with game(godot, project, {**game_env, "DBO_MCP_TOKEN": ""}) as process:
            await asyncio.sleep(0.4)
            assert process.poll() is None
            assert "No DBO bridge is listening" in (await call("status"))["reason"]

        with game(godot, project, game_env) as process:
            settings = await wait_for_entry(process, "main_menu")
            assert any(
                row["path"].endswith("/LanguageOption")
                for row in settings["native_controls"]
            )
            assert not settings["flyout"]["open"]
            opened = (await call("open_settings", entry="main_menu"))["flyout"]
            assert opened["open"] and opened["search_has_focus"]
            searched = (await call("search_settings", query="FORGE"))["flyout"]
            labels = {row["text"] for row in searched["visible_controls"]}
            assert {"Gambler's forge odds", "Fusion forge"} <= labels and not searched[
                "visible_tabs"
            ]
            empty = (await call("search_settings", query="no fixture result"))["flyout"]
            assert empty["no_results_text"] and not empty["visible_controls"]
            cleared = (await call("search_settings", query=""))["flyout"]
            assert (
                cleared["selected_tab"] == opened["selected_tab"]
                and cleared["visible_tabs"]
            )
            assert not (await call("close_settings"))["flyout"]["open"]
            denied = await session.call_tool("open_settings", {"entry": "in_game"})
            assert denied.isError and "unavailable" in denied.content[0].text

            reader, writer = await asyncio.open_connection("127.0.0.1", int(port))
            writer.write(b'{"token":"wrong","action":"close_settings"}\n')
            await writer.drain()
            assert await asyncio.wait_for(reader.read(), timeout=2) == b""
            writer.close()
            await writer.wait_closed()

        with game(godot, project, game_env, "--in-game") as process:
            await wait_for_entry(process, "in_game")
            assert (await call("open_settings", entry="in_game"))["flyout"]["open"]
            assert (await call("search_settings", query="fusion"))["flyout"][
                "visible_controls"
            ]

        assert not list((project / "data").rglob("dbo_settings.json"))
    print(
        "MCP smoke passed: disabled launch, native entry, anchored entry, search, close, and authentication."
    )


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(
            "Usage: uv run --script apps/mcp/smoke.py /absolute/path/to/godot"
        )
    cache = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache"))
    cache.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="dbo-mcp-", dir=cache) as directory:
        project = Path(directory)
        (project / "project.godot").write_text(
            'config_version=5\n[application]\nconfig/name="DBO MCP Smoke"\n'
        )
        for name, source in {
            "override.cfg": REPO / "override.cfg",
            "dbo": REPO / "src",
            "dbo_mcp_bridge.gd": HERE / "bridge.gd",
            "fixture.gd": HERE / "fixture.gd",
        }.items():
            (project / name).symlink_to(source)
        asyncio.run(check(str(Path(sys.argv[1]).resolve()), project))
