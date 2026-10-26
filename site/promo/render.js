const { chromium } = require('playwright');
const fs = require('fs');
const [S, url, outDir, durS, fps, only] = process.argv.slice(2);
const F = S + '/fonts/node_modules/';
const b64 = p => fs.readFileSync(F + p).toString('base64');
const css = `@font-face{font-family:"Bricolage Grotesque";font-weight:200 800;font-stretch:75% 100%;src:url(data:font/woff2;base64,${b64('@fontsource-variable/bricolage-grotesque/files/bricolage-grotesque-latin-wdth-normal.woff2')}) format("woff2");}
@font-face{font-family:"Atkinson Hyperlegible";font-weight:400;src:url(data:font/woff2;base64,${b64('@fontsource/atkinson-hyperlegible/files/atkinson-hyperlegible-latin-400-normal.woff2')}) format("woff2");}
@font-face{font-family:"Atkinson Hyperlegible";font-weight:700;src:url(data:font/woff2;base64,${b64('@fontsource/atkinson-hyperlegible/files/atkinson-hyperlegible-latin-700-normal.woff2')}) format("woff2");}`;
(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 540, height: 960 }, deviceScaleFactor: 2 });
  await page.route(/fonts\.(googleapis|gstatic)\.com/, r => r.request().url().includes('googleapis') ? r.fulfill({ contentType: 'text/css', body: css }) : r.abort());
  await page.goto(url);
  await page.evaluate(() => document.fonts.ready);
  await page.waitForTimeout(300);
  const times = only ? only.split(',').map(Number) : [...Array(Math.round(durS * fps)).keys()].map(i => i / fps);
  let n = 0;
  for (const t of times) {
    await page.evaluate(ms => document.getAnimations().forEach(a => { a.pause(); a.currentTime = ms; }), t * 1000);
    await page.screenshot({ path: `${outDir}/f${String(n++).padStart(4, '0')}.png` });
  }
  await browser.close();
})();
