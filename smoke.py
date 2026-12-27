"""Check the zipped bundle on a clean macOS runner, away from the build prefix."""
from pathlib import Path
import subprocess
import tempfile

with tempfile.TemporaryDirectory() as tmp:
    subprocess.run(["ditto", "-x", "-k", "Rnote-Cursor-Test-arm64.zip", tmp], check=True)
    app = Path(tmp) / "Rnote-Cursor-Test.app"
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
    proc = subprocess.Popen([app / "Contents/MacOS/Rnote"], cwd=tmp)
    try:
        code = proc.wait(timeout=15)
    except subprocess.TimeoutExpired:
        print("Rnote stayed running for 15 seconds after extraction.")
    else:
        raise SystemExit(f"Rnote exited during startup with status {code}")
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
