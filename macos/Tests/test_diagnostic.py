#!/usr/bin/env python3
"""Exercise the macOS diagnostic with synthetic filesystem and tool responses."""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest


DIAGNOSTIC = Path(__file__).resolve().parents[1] / "diagnose.sh"


class DiagnosticTest(unittest.TestCase):
    def test_synthetic_installations_and_redaction(self):
        with tempfile.TemporaryDirectory() as workspace:
            root = Path(workspace)
            bin_dir = root / "bin"
            bin_dir.mkdir()
            for name, response in {
                "uname": '[[ $1 == -s ]] && echo Darwin || echo arm64',
                "id": 'echo fixtureuser',
                "sysctl": 'echo 1',
                "sw_vers": 'echo 15.1',
                "PlistBuddy": '[[ $2 == *Identifier ]] && echo com.kingsisle.wizard101 || echo fixtureuser',
                "file": 'echo "Mach-O universal binary fixtureuser arm64 x86_64"',
            }.items():
                self.write_executable(bin_dir / name, "#!/bin/bash\n" + response + "\n")

            home = root / "fixtureuser"
            applications = root / "system" / "Applications"
            external = root / "personal-drive"
            wine = home / "Applications/Wizard101.app/Contents/SharedSupport/wine/bin"
            files = [
                wine / "wine64",
                home / "Applications/Wizard101.app/Contents/SharedSupport/drive_c/Program Files/Wizard101/WizardGraphicalClient.exe",
                home / "Library/Application Support/Pirate101/personal-dir/Captains.log",
                home / "Library/Application Support/Pirate101/personal-dir/accounts.json",
                applications / "CrossOver.app/Contents/SharedSupport/CrossOver/bin/wine64",
                home / "Library/Application Support/CrossOver/Bottles/personal-bottle/drive_c/Program Files/Wizard101/Wizard101.exe",
                external / "Pirate101.app/Contents/Resources/Pirate.exe",
            ]
            marker = b"CREDENTIAL_MARKER_9282"
            for path in files:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(marker)
            (wine / "wine").symlink_to(files[5])

            script = DIAGNOSTIC.read_text(encoding="utf-8")
            substitutions = {
                "export PATH=/usr": f'export PATH="{bin_dir}":/usr',
                "/usr/libexec/PlistBuddy": f'"{bin_dir / "PlistBuddy"}"',
                "in /Applications ": f'in "{applications}" ',
                '"/Library/Application Support"': f'"{root / "system" / "Library/Application Support"}"',
            }
            for original, replacement in substitutions.items():
                self.assertIn(original, script)
                script = script.replace(original, replacement)
            fixture_script = root / DIAGNOSTIC.name
            fixture_script.write_text(script, encoding="utf-8")
            before = self.inventory(root)

            output = self.run_diagnostic(fixture_script, home, external)
            for expected in (
                "WizardGraphicalClient.exe",
                "Pirate.exe",
                "Captains.log",
                "CrossOver.app/Contents/SharedSupport/CrossOver/bin/wine64",
                "CrossOver/Bottles/<other>/drive_c/Program Files/Wizard101/Wizard101.exe",
                "CFBundleIdentifier = com.kingsisle.wizard101",
                "CFBundleExecutable unavailable or redacted",
            ):
                self.assertIn(expected, output)
            for private in (
                "fixtureuser",
                "personal-dir",
                "personal-drive",
                "personal-bottle",
                "accounts.json",
                marker.decode(),
            ):
                self.assertNotIn(private, output)
            self.assertEqual(output.count("architectures = arm64 x86_64"), 2)
            self.assertEqual(self.inventory(root), before)

            self.write_executable(bin_dir / "id", "#!/bin/bash\necho wine\n")
            output = self.run_diagnostic(fixture_script, home, external)
            self.assertIn("/<private>/bin/wine64", output)
            self.assertNotIn("/wine/", output)

    @staticmethod
    def write_executable(path, content):
        path.write_text(content, encoding="utf-8")
        path.chmod(0o755)

    @staticmethod
    def inventory(root):
        entries = {}
        for path in root.rglob("*"):
            if path.is_symlink():
                entries[path] = os.readlink(path)
            elif path.is_file():
                entries[path] = path.read_bytes()
            else:
                entries[path] = None
        return entries

    def run_diagnostic(self, script, home, external):
        result = subprocess.run(
            ["bash", str(script), str(external)],
            env={"HOME": str(home), "PATH": os.defpath},
            capture_output=True,
            text=True,
            timeout=15,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout


if __name__ == "__main__":
    unittest.main()
