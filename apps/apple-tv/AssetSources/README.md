# MyPremierePlus artwork

From `apps/apple-tv`, run the following command with the original 1254 × 1254 artwork. This refreshes the native iPhone, iPad and Apple TV catalogues from a single approved source.

```sh
swift Scripts/prepare-ribbon.swift "/path/to/Gold Ribbon P Plus Cinema Icon.png"
```

The script verifies the master SHA-256 digest before writing the exports. The expected digest is `16cff1f617e2dd980a2a9db259011cf8aba711bcd64601ccdc39cab2b792b54d`.

See the [Apple TV asset notes](../TVApp/ASSET-NOTES.md) for asset names, layer composition and sizes.
