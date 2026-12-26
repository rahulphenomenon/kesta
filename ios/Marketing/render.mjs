// Renders every App Store asset into out/. See README.md.
import { execFileSync } from 'node:child_process';
import { mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { card, screenshot, store } from './art.js';

const { chromium } = createRequire(import.meta.url)('playwright');
const here = dirname(fileURLToPath(import.meta.url));
const out = join(here, 'out'), temp = join(here, 'node_modules/.render');
const copy = JSON.parse(readFileSync(join(here, 'copy.json'), 'utf8'));
const only = process.argv[2]; // store, screenshots or preview
const ffmpeg = (...args) => execFileSync('ffmpeg', ['-v', 'error', '-y', ...args], { stdio: 'inherit' });
const probe = (file, entries) => execFileSync('ffprobe', ['-v', 'error', '-select_streams', 'v:0', '-show_entries', entries, '-of', 'csv=p=0', file]).toString().trim();

mkdirSync(out, { recursive: true });
mkdirSync(temp, { recursive: true });
writeFileSync(join(here, 'fonts.css'), [[200, 'jetbrains-mono', 'JetBrains Mono'], [400, 'inter', 'Inter'], [600, 'inter', 'Inter']]
  .map(([weight, file, family]) => `@font-face{font-family:"${family}";font-weight:${weight};src:url(node_modules/@fontsource/${file}/files/${file}-latin-${weight}-normal.woff2)}`).join('\n'));

const browser = await chromium.launch();
async function render(html, width, height, file) {
  const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 });
  const source = join(here, '.page.html');
  writeFileSync(source, html);
  await page.goto(pathToFileURL(source).href);
  await page.evaluate(() => Promise.all([document.fonts.ready, ...[...document.images].map((image) => image.decode())]));
  await page.screenshot({ path: file });
  await page.close();
  rmSync(source);
  // App Store Connect refuses images with an alpha channel.
  const flat = `${file}.rgb.png`;
  ffmpeg('-i', file, '-pix_fmt', 'rgb24', flat);
  execFileSync('mv', [flat, file]);
}

if (!only || only === 'store') {
  // Sizes and safe areas (x, y, width, height): App Store Connect Help, "Creative assets specifications".
  await render(store({ width: 3840, height: 1646, safe: [1097, 493, 1646, 661] }), 3840, 1646, join(out, 'header-3840x1646.png'));
  await render(store({ width: 3840, height: 2560, safe: [836, 765, 2168, 1030], headline: 'Intervals, coached' }), 3840, 2560, join(out, 'search-results-3840x2560.png'));
  await render(store({ width: 5244, height: 2950, safe: [1921, 994, 1402, 962] }), 5244, 2950, join(out, 'universal-5244x2950.png'));
}

if (!only || only === 'screenshots') {
  for (const [index, shot] of copy.screenshots.entries()) {
    const ratio = probe(join(here, 'captures', shot.capture), 'stream=width,height').replace(',', ' / ');
    const name = `screenshot-${index + 1}-${shot.capture.replace('.png', '')}-1320x2868.png`;
    await render(screenshot({ width: 1320, height: 2868, ratio, ...shot }), 1320, 2868, join(out, name));
  }
}

if (!only || only === 'preview') {
  const [width, height, fade] = [886, 1920, 0.4];
  const bt709 = ['-colorspace', 'bt709', '-color_primaries', 'bt709', '-color_trc', 'iec61966-2-1', '-color_range', 'tv'];
  // Simulator recordings hold sRGB values under a Display P3 tag; this corrects the tag.
  const rec709 = 'setparams=color_primaries=bt709:colorspace=bt709:color_trc=iec61966-2-1:range=tv';
  const parts = [];
  for (const [index, part] of copy.preview.entries()) {
    const file = join(temp, `part-${index}.mp4`);
    const encode = ['-r', '30', '-an', '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '8', '-pix_fmt', 'yuv420p', ...bt709, file];
    if (part.clip) {
      // The screen itself, filling the frame: the capture is a hair taller than the preview.
      ffmpeg('-ss', `${part.from}`, '-i', join(here, 'captures', part.clip), '-t', `${part.seconds}`,
        '-vf', `setpts=(PTS-STARTPTS)/${part.speed ?? 1},scale=${width}:-2:flags=lanczos,crop=${width}:${height}:0:0,tpad=stop_mode=clone:stop_duration=${part.seconds},fps=30,${rec709}`, ...encode);
    } else {
      const image = join(temp, `card-${index}.png`);
      await render(card({ width, height, title: part.card ?? part.end, detail: part.detail, icon: part.end && '../../docs/media/app-icon.png' }), width, height, image);
      ffmpeg('-loop', '1', '-i', image, '-t', `${part.seconds}`, '-vf', 'scale=out_color_matrix=bt709:out_range=tv', ...encode);
    }
    parts.push({ file, seconds: part.seconds });
  }
  let chain = '', last = '[0:v]', at = 0;
  parts.slice(0, -1).forEach((part, index) => {
    at += part.seconds - fade;
    chain += `${last}[${index + 1}:v]xfade=transition=fade:duration=${fade}:offset=${at.toFixed(3)}[v${index}];`;
    last = `[v${index}]`;
  });
  const total = at + parts.at(-1).seconds;
  if (total < 15 || total > 30) throw new Error(`An app preview runs 15 to 30 seconds; this one is ${total.toFixed(1)}.`);
  // H.264 High 4.0 at 10–12 Mbps, 30 fps, with a silent stereo AAC track: the App Store's spec.
  ffmpeg(...parts.flatMap(({ file }) => ['-i', file]), '-f', 'lavfi', '-i', 'anullsrc=channel_layout=stereo:sample_rate=48000',
    '-filter_complex', chain.slice(0, -1), '-map', last, '-map', `${parts.length}:a`, '-t', total.toFixed(3),
    '-c:v', 'libx264', '-profile:v', 'high', '-level', '4.0', '-b:v', '11M', '-minrate', '11M', '-maxrate', '11M', '-bufsize', '11M', '-x264-params', 'nal-hrd=cbr:force-cfr=1',
    '-pix_fmt', 'yuv420p', ...bt709, '-r', '30', '-c:a', 'aac', '-b:a', '256k', '-movflags', '+faststart', join(out, 'app-preview-886x1920.mp4'));
}
await browser.close();
rmSync(join(here, 'fonts.css'));
