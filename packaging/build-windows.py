"""Build the Windows x64 portable ZIP from a committed revision (requires Python and Git)."""
import os
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile

ROOT = Path(__file__).resolve().parents[1]
ASSET = "Codex-iPhone-Notifier-Windows-x64.zip"


def ship(name):
    path = Path(name)
    if len(path.parts) == 1:
        return path.suffix in {".ps1", ".cmd", ".vbs", ".ico", ".cs", ".md"} or name == "LICENSE"
    if name.startswith("outputs/"):
        return path.suffix in {".ps1", ".psm1", ".html", ".md"} or name.endswith(".config.example.json")
    return name.startswith(("locales/", "docs/"))


def main():
    revision = sys.argv[1] if len(sys.argv) > 1 else "HEAD"
    commit = subprocess.check_output(["git", "rev-parse", "--verify", revision + "^{commit}"],
                                     cwd=ROOT, text=True).strip()
    compiler = Path(os.environ["WINDIR"]) / "Microsoft.NET/Framework64/v4.0.30319/csc.exe"
    dist = ROOT / "dist"
    dist.mkdir(exist_ok=True)
    with TemporaryDirectory(dir=dist) as tmp:
        stage = Path(tmp)
        source = stage / "source.zip"
        subprocess.run(["git", "archive", "--format=zip", "-o", str(source), commit], cwd=ROOT, check=True)
        bundle = stage / ASSET
        with ZipFile(source) as tracked, ZipFile(bundle, "w", compression=ZIP_DEFLATED) as output:
            for item in tracked.infolist():
                if not item.is_dir() and ship(item.filename):
                    output.writestr(item.filename, tracked.read(item))
            launcher = tracked.extract("packaging/Launcher.cs", stage)
            icon = tracked.extract("AppIcon.ico", stage)
            exe = stage / "CodexMonitorGui.exe"
            subprocess.run([str(compiler), "/nologo", "/target:winexe", "/platform:x64",
                            "/optimize+", "/reference:System.Windows.Forms.dll",
                            "/win32icon:" + icon, "/out:" + str(exe), launcher], check=True)
            output.write(exe, exe.name)
        bundle.replace(dist / ASSET)
    print(f"{commit} -> {dist / ASSET}")


if __name__ == "__main__":
    main()

