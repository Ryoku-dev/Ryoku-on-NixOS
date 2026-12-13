import os
from pathlib import Path
import time

root = Path(os.environ["WATCH_TEST_DIR"])
i = 0
while True:
    i += 1
    for name in ("first", "second"):
        temp = root / (name + ".tmp")
        temp.write_text(str(i))
        temp.replace(root / name)
    time.sleep(0.002)
