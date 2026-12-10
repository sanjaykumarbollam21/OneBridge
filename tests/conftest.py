import os
import sys
import tempfile

# Ensure workspace root is in sys.path
root_dir = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
if root_dir not in sys.path:
    sys.path.insert(0, root_dir)

# Isolate all pytest DB operations from the user's live beru.db so running
# tests or scripts/verify.ps1 never drops tables in a running Hub's database.
_PYTEST_DB_PATH = os.path.join(
    tempfile.gettempdir(), f"onebridge_pytest_{os.getpid()}.db"
).replace("\\", "/")
os.environ.setdefault("ONEBRIDGE_DATABASE_URL", f"sqlite:///{_PYTEST_DB_PATH}")


def pytest_sessionfinish(session, exitstatus):
    try:
        from hub.db import engine

        engine.dispose()
    except Exception:
        pass
    if os.path.exists(_PYTEST_DB_PATH):
        try:
            os.remove(_PYTEST_DB_PATH)
        except OSError:
            pass
