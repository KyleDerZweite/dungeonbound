# /// script
# requires-python = ">=3.11"
# dependencies = ["mcp>=1.26,<2"]
# ///

import asyncio
import json
import os
from typing import Annotated, Literal

from mcp.server.fastmcp import FastMCP
from mcp.server.fastmcp.exceptions import ToolError
from pydantic import Field

HOST = "127.0.0.1"
PORT = 49731
VERSION = 1
mcp = FastMCP("Dungeonbound Overlay", log_level="WARNING")


async def exchange(port: int, request: dict[str, str | int]) -> dict[str, object]:
    reader, writer = await asyncio.open_connection(HOST, port, limit=65536)
    try:
        writer.write(json.dumps(request).encode() + b"\n")
        await writer.drain()
        line = await reader.readline()
    finally:
        writer.close()
        await writer.wait_closed()
    if not line:
        raise ToolError(
            "The bridge closed the connection. Check that the game and MCP server use the same DBO_MCP_TOKEN."
        )
    reply = json.loads(line)
    if (
        not isinstance(reply, dict)
        or reply.get("version") != VERSION
        or not isinstance(reply.get("result"), dict)
    ):
        raise ToolError("The listener returned an incompatible DBO bridge response.")
    return reply["result"]


async def call(action: str, **arguments: str) -> dict[str, object]:
    token = os.environ.get("DBO_MCP_TOKEN", "")
    if not 32 <= len(token) <= 128:
        raise ToolError(
            "Set DBO_MCP_TOKEN to the same 32-to-128-character token used by the game."
        )
    try:
        port = int(os.environ.get("DBO_MCP_PORT") or PORT)
    except ValueError:
        port = 0
    if not 1024 <= port <= 65535:
        raise ToolError("DBO_MCP_PORT must be an integer from 1024 to 65535.")

    request = {"version": VERSION, "token": token, "action": action, **arguments}
    try:
        result = await asyncio.wait_for(exchange(port, request), timeout=2)
    except ConnectionRefusedError:
        raise ToolError(
            f"No DBO bridge is listening at {HOST}:{port}. Start the game with the developer bridge enabled and check its log."
        ) from None
    except TimeoutError:
        raise ToolError(
            f"The DBO bridge at {HOST}:{port} did not respond in time."
        ) from None
    except (OSError, ValueError):
        raise ToolError(
            f"Could not read a valid DBO bridge response from {HOST}:{port}."
        ) from None
    if "error" in result:
        raise ToolError(str(result["error"]))
    return result


@mcp.tool()
async def status() -> dict[str, object]:
    """Report whether the game bridge is connected and the overlay loader is ready."""
    try:
        return await call("status")
    except ToolError as error:
        return {"connected": False, "loader_ready": False, "reason": str(error)}


@mcp.tool()
async def inspect_settings() -> dict[str, object]:
    """Inspect native Settings controls, both DBO entries, and the flyout's visible controls."""
    return await call("inspect_settings")


@mcp.tool()
async def open_settings(entry: Literal["main_menu", "in_game"]) -> dict[str, object]:
    """Press the visible DBO Settings entry in the native Options panel or the in-game DBO button."""
    return await call("open_settings", entry=entry)


@mcp.tool()
async def search_settings(
    query: Annotated[str, Field(max_length=120)],
) -> dict[str, object]:
    """Enter a query in the open flyout and return the visible results. An empty query clears it."""
    return await call("search_settings", query=query)


@mcp.tool()
async def close_settings() -> dict[str, object]:
    """Dismiss the DBO Settings flyout through its click-outside handler."""
    return await call("close_settings")


if __name__ == "__main__":
    mcp.run(transport="stdio")
