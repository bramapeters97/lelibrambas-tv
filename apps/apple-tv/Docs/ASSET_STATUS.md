# Asset status

## Production branding source

The tvOS catalogue uses the supplied Gold Ribbon P Plus Cinema Icon master for MyPremierePlus. The ribbon and plus occupy separate transparent planes over an opaque background. The in-app emblem is transparent and preserves the original highlights. See [the preparation script and master checksum](../AssetSources/README.md) and [platform sizes](../TVApp/ASSET-NOTES.md).

The new iOS target selects RibbonIcon for iPhone and iPad and uses RibbonLaunch on a dark launch background. Standard, dark and tinted icons are separate renditions. The previous staged icon is retained as source, with the new catalogue selected in both target configurations.

## Release gate

The checked-in icon and Top Shelf imagery is the requested production branding. Before signing a distribution archive, the owner must still review the focused icon and Top Shelf crops on real Apple TV hardware or Simulator and confirm distribution rights. Preserve the existing asset names, roles, dimensions, layer order, and alpha requirements.

Do not use private family photographs, media frames, personal filenames, or other archive content as app-icon or Top Shelf artwork. Xcode's asset compiler and App Store Connect must validate the current production assets on the rented Mac.

## Screenshot status

No App Store screenshot is claimed as final from this Windows host. The deterministic Debug fixture states and `Scripts/capture-app-store-screenshots.sh` produce dimension-checked, opaque 1920 x 1080 or 3840 x 2160 captures on a tvOS simulator. Final screenshots must be reviewed with the approved artwork visible before upload.
