# The layout of the disk image window, read by dmgbuild. Values passed with -D arrive in `defines`.
import os

app = defines["app"]  # noqa: F821
name = os.path.basename(app)

format = "ULFO"
filesystem = "APFS"
files = [app]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(app, "Contents/Resources/AppIcon.icns")
# No hide_extensions: it adds Finder metadata to the app, which breaks its signature. Finder hides .app by default.

# Keep in step with make-background.swift, which draws a keycap behind each icon.
background = defines["background"]  # noqa: F821
# The height includes the title bar. The picture is taller still, so no gap can show below it.
window_rect = ((240, 200), (680, 488))
icon_locations = {name: (178, 200), "Applications": (502, 200)}
icon_size = 120
text_size = 13

default_view = "icon-view"
arrange_by = None
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
