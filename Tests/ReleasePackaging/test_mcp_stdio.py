"""End-to-end stdio integration tests for the compiled DynoMCP helper binary."""
import hashlib
import json
import os
import pathlib
import socket
import subprocess
import sys
import tempfile
import threading
import unittest


BINARY = os.environ.get("DYNO_MCP_BIN")


def socket_path_for(support_dir: str) -> str:
    preferred = os.path.join(support_dir, "mcp.sock")
    if len(preferred.encode("utf-8")) < 100:
        return preferred
    digest = hashlib.sha256(support_dir.encode("utf-8")).hexdigest()[:12]
    return f"/tmp/dyno-mcp-{digest}.sock"


@unittest.skipUnless(BINARY and os.path.isfile(BINARY), "Set DYNO_MCP_BIN to run DynoMCP stdio tests")
class DynoMCPStdioTests(unittest.TestCase):
    def run_session(self, requests, data_dir):
        env = dict(os.environ, DYNO_DATA_DIR=str(data_dir))
        payload = "\n".join(json.dumps(r) for r in requests) + "\n"
        proc = subprocess.run([BINARY], input=payload, text=True, capture_output=True, env=env, timeout=20)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        lines = [line for line in proc.stdout.splitlines() if line.strip()]
        return [json.loads(line) for line in lines]

    def test_handshake_lists_all_tools_and_blocks_when_disabled(self):
        with tempfile.TemporaryDirectory() as tmp:
            replies = self.run_session([
                {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05"}},
                {"jsonrpc": "2.0", "method": "notifications/initialized"},
                {"jsonrpc": "2.0", "id": 2, "method": "ping"},
                {"jsonrpc": "2.0", "id": 3, "method": "tools/list"},
                {"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "dyno_calculate", "arguments": {"expression": "2+2"}}},
            ], tmp)
            # Notification produced no reply -> 4 responses total.
            self.assertEqual([r["id"] for r in replies], [1, 2, 3, 4])
            self.assertEqual(replies[0]["result"]["serverInfo"]["name"], "dyno")
            tools = replies[2]["result"]["tools"]
            self.assertEqual(len(tools), 14)
            names = {t["name"] for t in tools}
            self.assertIn("dyno_pdf_tool", names)
            self.assertIn("dyno_image_tool", names)
            self.assertIn("dyno_eye_break", names)
            # Disabled by default -> returns clear isError=True.
            self.assertTrue(replies[3]["result"]["isError"])

    def test_stateless_tools_work_end_to_end_when_enabled(self):
        with tempfile.TemporaryDirectory() as tmp:
            state = {"preferences": {"mcpEnabled": True}}
            (pathlib.Path(tmp) / "state.json").write_text(json.dumps(state))
            qr_path = str(pathlib.Path(tmp) / "code.png")
            pdf_path = str(pathlib.Path(tmp) / "out.pdf")

            replies = self.run_session([
                {"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "dyno_calculate", "arguments": {"expression": "sha256 hello"}}},
                {"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "dyno_image_tool", "arguments": {"operation": "qr_code", "text": "https://saryam.com", "output": qr_path}}},
                {"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "dyno_image_tool", "arguments": {"operation": "info", "path": qr_path}}},
                {"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "dyno_pdf_tool", "arguments": {"operation": "images_to_pdf", "paths": [qr_path], "output": pdf_path}}},
                {"jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": {"name": "dyno_pdf_tool", "arguments": {"operation": "info", "path": pdf_path}}},
            ], tmp)
            self.assertFalse(replies[0]["result"]["isError"])
            self.assertIn("2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824", replies[0]["result"]["content"][0]["text"])
            self.assertTrue(os.path.isfile(qr_path))
            img_info = json.loads(replies[2]["result"]["content"][0]["text"])
            self.assertEqual(img_info["width"], 512)
            self.assertTrue(os.path.isfile(pdf_path))
            pdf_info = json.loads(replies[4]["result"]["content"][0]["text"])
            self.assertEqual(pdf_info["pageCount"], 1)

    def test_forwards_live_requests_over_unix_socket(self):
        with tempfile.TemporaryDirectory() as tmp:
            sock_path = socket_path_for(tmp)
            if os.path.exists(sock_path):
                os.unlink(sock_path)
            srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            srv.bind(sock_path)
            srv.listen(4)
            received = []

            def serve_one():
                conn, _ = srv.accept()
                with conn:
                    data = b""
                    while b"\n" not in data:
                        chunk = conn.recv(4096)
                        if not chunk:
                            break
                        data += chunk
                    req = json.loads(data.decode("utf-8").strip())
                    received.append(req)
                    reply = {
                        "jsonrpc": "2.0",
                        "id": req["id"],
                        "result": {"content": [{"type": "text", "text": "live-from-dyno"}], "isError": False},
                    }
                    conn.sendall((json.dumps(reply) + "\n").encode("utf-8"))

            t = threading.Thread(target=serve_one, daemon=True)
            t.start()
            try:
                replies = self.run_session([
                    {"jsonrpc": "2.0", "id": 9, "method": "tools/call", "params": {"name": "dyno_status", "arguments": {}}},
                ], tmp)
            finally:
                t.join(timeout=5)
                srv.close()
                if os.path.exists(sock_path):
                    os.unlink(sock_path)

            self.assertEqual(len(received), 1)
            self.assertEqual(received[0]["params"]["name"], "dyno_status")
            self.assertEqual(replies[0]["result"]["content"][0]["text"], "live-from-dyno")


if __name__ == "__main__":
    unittest.main()
