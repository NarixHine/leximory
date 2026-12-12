# Leximory lawn artwork

Home looks across the meadow, while Review and loading show the grass up close. The daytime scenes use fresh greens and diffuse light. At night the grass takes on cooler blue and pine tones, with silver accents against dark backgrounds.

## Bundled images

The built-in imagegen tool painted both Home and Review pairs and the dark loading lawn in December 2026. The light loading lawn and cat sprites are unchanged.

| Surface | Light | Dark |
| --- | --- | --- |
| Home | [Wallpaper](../../apps/leximory-ios/App/Resources/Assets.xcassets/HomeWallpaperLight.imageset/wallpaper.png) | [Wallpaper](../../apps/leximory-ios/App/Resources/Assets.xcassets/HomeWallpaperDark.imageset/wallpaper.png) |
| Review | [Meadow](../../apps/leximory-ios/App/Resources/Assets.xcassets/ReviewMeadowLight.imageset/meadow.png) | [Meadow](../../apps/leximory-ios/App/Resources/Assets.xcassets/ReviewMeadowDark.imageset/meadow.png) |
| Loading | [Original lawn](../../apps/leximory-ios/App/Resources/Loading/lawn.png) | [Night lawn](../../apps/leximory-ios/App/Resources/Loading/lawn-dark.png) |

**Home.** The white cat sits against a cool blue sky with pale lilac haze. The black cat sits against indigo hills. Both slopes descend to the right, beginning in the bottom fifth of the painting. Anchor the bottom edge to keep the grass visible in wide windows. Frame each cat toward the left margin on iPad and use the open sky behind stacked phone cards. In phone landscape, crop to the right of the cat so it stays out of the gaps between scrolling rows. Center custom photos. Use the same crop for the wallpaper preview, card blur and ink sampling.

**Review.** The 4∶3 paintings are opaque. Grass continues through all four edges. Rotate the master clockwise for portrait, then center and aspect-fill it. The middle stays open for pills and moving cats. Keep the background stationary during scrolling and keyboard transitions.

[ReviewMeadow](../../apps/leximory-ios/App/Review/ReviewMeadow.swift) samples nine feathered patches of clover and seed heads from each master. The patch centers, dimensions and stem pivots use a 720 × 540 reference frame. When replacing a painting, check that both appearances still share the same landmarks. The painting and patches rotate together before cropping. Reduce Motion keeps the original painting still. Opening an exercise also pauses the breeze and pollen.

The cat passes beneath the six tall grass clusters, even when the painting rotates for portrait. The three low clover clusters overlap the fur only when the cat passes behind them. Their overlap fades through a 24 pt band around the root. Only the blades, seed heads and flowers within the nine patches participate. Their masks use the day painting’s pale highlights and saturated greens or the night painting’s silver highlights. Check both appearances after a palette change.

The running cat uses the existing sprite sheet. Frame four marks full extension, when the cat rises and its shadow softens. Grass and seeds scatter at paw contact and settle after landing. Check a long diagonal run in each direction and a second tap during a run.

**Loading.** The night lawn has a transparent perimeter. Check the cat at rest and in motion over black and elevated charcoal surfaces. The vocabulary check moves the cat farther toward the edges than the loading indicator does.

## Saved words widget studies

These are simulated small and medium widgets in both appearances. They use the bundled fonts, cat sprites and 30-day sample data. The widget extension still uses its original mesh.

- [Hillside](lawn-studies/hillside.png) uses the cumulative chart as the edge of the lawn. The cat sits on the small widget and runs on the medium one.
- [Horizon](lawn-studies/horizon.png) keeps the Home landscape below the numerals and chart.
- [Paper](lawn-studies/paper.png) keeps the inset metric panel and sets the chart on the Review meadow.
