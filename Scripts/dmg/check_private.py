"""Fails if any file under a folder contains this user's name or a home folder, as UTF-8 or UTF-16."""
import getpass
import os
import sys

home = os.path.expanduser("~")
found = False
words = [home, "/Users/"]
# On a build machine the user name is a common word, such as "runner", and says nothing about anyone.
if not os.environ.get("CI") and len(getpass.getuser()) > 3:
    words.append(getpass.getuser())
needles = [word.encode(coding) for word in words for coding in ("utf-8", "utf-16-le", "utf-16-be")]
for folder, _, files in os.walk(sys.argv[1]):
    for name in files:
        path = os.path.join(folder, name)
        if os.path.islink(path):
            continue
        with open(path, "rb") as file:
            data = file.read()
        if any(needle in data for needle in needles):
            print(f"Contains this Mac's user name or home folder: {path}")
            found = True
sys.exit(found)
