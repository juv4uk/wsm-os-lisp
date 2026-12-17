from __future__ import annotations

import json
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts" / "probe-fpc-archive-identity.sh"


class FpcArchiveIdentityManifestTests(unittest.TestCase):
    def test_embedded_manifest_writer_executes_and_preserves_identity(self):
        source = SCRIPT.read_text(encoding="utf-8")
        match = re.search(r"<<'PY'\\n(.*?)\\nPY\\n", source, re.DOTALL)
        self.assertIsNotNone(match, "manifest writer heredoc must remain discoverable")
        program = match.group(1)

        values = [
            "a" * 40,
            "b" * 40,
            "3.3.1-12345-gaaaaaaaaaa",
            "c" * 64,
            "bin/ppcrossx64",
            "d" * 40,
            "e" * 40,
            "3.3.1-12344-gdddddddddd",
            "f" * 64,
            "false",
            "true",
            "false",
        ]
        with tempfile.TemporaryDirectory() as temporary:
            completed = subprocess.run(
                [sys.executable, "-c", program, *values],
                cwd=temporary,
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertEqual(
                completed.returncode,
                0,
                msg=f"manifest writer failed: {completed.stderr}",
            )
            manifest_path = Path(temporary) / "a6-archive-identity.json"
            self.assertTrue(manifest_path.is_file())
            record = json.loads(manifest_path.read_text(encoding="utf-8"))

        self.assertEqual(record["schema"], "wsm-fpc-archive-identity/4")
        self.assertEqual(record["published_fpcsrc_commit"], values[0])
        self.assertEqual(record["published_build_commit"], values[1])
        self.assertEqual(record["published_compiler_version"], values[2])
        self.assertEqual(record["archive_sha256"], values[3])
        self.assertEqual(record["compiler_path_in_extraction"], values[4])
        self.assertFalse(record["current_pin_matches_published_snapshot"])
        self.assertTrue(record["source_claimed_published"])
        self.assertFalse(record["public_fpcsrc_commit_fetch_verified"])
        self.assertFalse(record["pin_changed"])


if __name__ == "__main__":
    unittest.main()
