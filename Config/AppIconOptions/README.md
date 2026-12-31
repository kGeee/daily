# App icon options (Slice)

`Daily/Assets.xcassets/AppIcon.appiconset` holds the icon that ships. Two versions of the Slice icon are kept here:

- `first.appiconset`: the version in the app now (white lit slice)
- `refined.appiconset`: the same mark with an orange lit slice

To switch, replace the shipping set with the other one:

```
rm -r Daily/Assets.xcassets/AppIcon.appiconset
cp -r Config/AppIconOptions/refined.appiconset Daily/Assets.xcassets/AppIcon.appiconset
```

Each set has light, dark and tinted iPhone icons at 1024 x 1024 and the Mac sizes. The light 1024 icon has no alpha channel, as the App Store requires. This folder isn't in any target.
