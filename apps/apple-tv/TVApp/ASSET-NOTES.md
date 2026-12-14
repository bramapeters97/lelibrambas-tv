# MyPremierePlus on Apple TV

The supplied Gold Ribbon P Plus Cinema Icon PNG is the raster master. The metallic finish and highlights use its original colours. The in-app RibbonEmblem keeps the original aspect ratio and a transparent background. RibbonLaunch provides a smaller transparent launch mark. The profile chooser uses the shared StockLake scene so that family history remains private before selection.

The brand asset catalogue lives under `TVApp/Base.lproj/Assets.xcassets`. Each icon stack puts the two pieces of the mark in front of a separate opaque backdrop. The small icon measures 400 × 240 and 800 × 480 pixels. The store icon measures 1280 × 768. Top Shelf uses widths of 1920 and 2320 at a height of 720 pixels and includes doubled resolutions.

The official artwork is prepared by [prepare-ribbon.swift](../Scripts/prepare-ribbon.swift). The local jingle remains in LaunchJingle.dataset. Additional themes are bundled once by the shared LeliBrambasCore package. The app preserves its technical bundle identifier and playback keys.
