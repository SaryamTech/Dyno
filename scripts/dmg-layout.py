"""Writes the Finder layout of the mounted installer: only Dyno, an arrow and the Applications folder."""
import pathlib
import sys

from ds_store import DSStore
from mac_alias import Alias

volume = pathlib.Path(sys.argv[1])
background = volume / ".background/installer.tiff"
with DSStore.open(str(volume / ".DS_Store"), "w+") as store:
    store["."]["vSrn"] = ("long", 1)
    store["."]["bwsp"] = {
        "ShowStatusBar": False, "ShowToolbar": False, "ShowTabView": False, "ShowPathbar": False, "ShowSidebar": False,
        "ContainerShowSidebar": False, "PreviewPaneVisibility": False, "SidebarWidth": 0,
        "WindowBounds": "{{240, 240}, {640, 428}}",  # The title bar takes 28 points.
    }
    store["."]["icvp"] = {
        "viewOptionsVersion": 1, "backgroundType": 2, "backgroundImageAlias": Alias.for_file(str(background)).to_bytes(),
        "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0,
        "arrangeBy": "none", "gridOffsetX": 0.0, "gridOffsetY": 0.0, "gridSpacing": 100.0,
        "iconSize": 128.0, "textSize": 13.0, "labelOnBottom": True, "showIconPreview": True, "showItemInfo": False,
        "scrollPositionX": 0.0, "scrollPositionY": 0.0,
    }
    store["Dyno.app"]["Iloc"] = (170, 190)
    store["Applications"]["Iloc"] = (470, 190)
    # Hidden anyway. For people who show hidden files, they are outside the window.
    for name in (".background", ".VolumeIcon.icns", ".DS_Store", ".fseventsd"):
        store[name]["Iloc"] = (170, 900)
