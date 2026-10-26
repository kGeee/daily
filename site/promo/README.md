# Promo video

`promo.html` is a 16.8-second 9:16 (1080×1920) promo, animated with CSS. `render.js` seeks the animations
frame by frame with Playwright and saves PNGs; ffmpeg joins them:

```
npm i @fontsource-variable/bricolage-grotesque @fontsource/atkinson-hyperlegible playwright   # in a folder <S>
node site/promo/render.js <S> file://$PWD/site/promo/promo.html <frames dir> 16.8 30
ffmpeg -framerate 30 -i <frames dir>/f%04d.png -c:v libx264 -pix_fmt yuv420p -crf 18 -movflags +faststart daily-promo-9x16.mp4
```

Edit copy or timing in `promo.html` (animation delays are seconds on the timeline). No audio: add music in
the app you post from.
