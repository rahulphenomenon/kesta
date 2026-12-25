// The marketing art, as HTML. Everything is drawn from Kesta's own idea: the shape of a session.

export const color = {
  ground: '#0E0E11', surface: '#18181C', raised: '#222227', hairline: '#2C2C32',
  ink: '#F1F0EA', inkMuted: '#9C9B94', signal: '#FF5A5F',
  recovery: '#2E2E2B', easy: '#4A4945', steady: '#7A7972', hard: '#B7B6AE',
};

/// A 4 × 4 minute session: [minutes, height, colour].
const session = [
  [8, 0.30, color.easy], [0.5, 0.52, color.steady], [0.7, 0.24, color.recovery], [0.5, 0.52, color.steady], [1.6, 0.24, color.recovery],
  [4, 0.88, color.hard], [3, 0.34, color.easy], [4, 0.88, color.signal], [3, 0.34, color.recovery],
  [4, 0.88, '#66655F'], [3, 0.34, color.recovery], [4, 0.88, '#66655F'], [6, 0.24, color.recovery],
];
const live = 7;

/// The session's shape, `width` × `height`, placed so the live rep sits at `focus` (0 to 1) of the
/// width. The bars run off both edges when `scale` is above 1.
export function shape({ width, height, gap, radius, scale = 1, focus }) {
  const minutes = session.reduce((sum, [m]) => sum + m, 0);
  const unit = (width * scale) / minutes;
  const before = session.slice(0, live).reduce((sum, [m]) => sum + m, 0);
  const shift = focus === undefined ? 0 : width * focus - (before + 2) * unit;
  let x = shift;
  let glow = '';
  const bars = session.map(([m, h, fill], index) => {
    const w = m * unit, tall = h * height;
    const bar = `<rect x="${x + gap / 2}" y="${height - tall}" width="${Math.max(w - gap, 2)}" height="${tall + radius}" rx="${Math.min(radius, (w - gap) / 2)}" fill="${fill}"/>`;
    if (index === live) glow = `<rect x="${x + gap / 2}" y="${height - tall}" width="${w - gap}" height="${tall}" rx="${radius}" fill="${color.signal}" filter="url(#glow)" opacity="0.5"/>`;
    // How far into the rep it is: the playhead, as in the app.
    const head = index === live ? `<rect x="${x + w * 0.42}" y="${height - tall - height * 0.07}" width="${Math.max(gap * 0.6, 3)}" height="${tall + height * 0.07}" rx="${gap * 0.3}" fill="${color.ink}"/>` : '';
    x += w;
    return bar + head;
  }).join('');
  return `<svg width="${width}" height="${height}" viewBox="0 0 ${width} ${height}" style="overflow:visible;display:block">
    <defs><filter id="glow" x="-100%" y="-50%" width="300%" height="200%"><feGaussianBlur stdDeviation="${height * 0.1}"/></filter></defs>${glow}${bars}</svg>`;
}

const page = (width, height, css, body) => `<!doctype html><meta charset="utf-8"><link rel="stylesheet" href="fonts.css"><style>
  *{box-sizing:border-box;margin:0}
  body{width:${width}px;height:${height}px;overflow:hidden;background:${color.ground};color:${color.ink};font-family:"SF Pro Display","SF Pro",Inter,sans-serif;position:relative;-webkit-font-smoothing:antialiased}
  .mono{font-family:"SF Mono","JetBrains Mono",monospace;font-variant-ligatures:none}
  ${css}</style><body>${body}</body>`;

/// Store art with one number over the live rep. What matters stays inside Apple's safe area.
export function store({ width, height, safe, headline }) {
  const [x, y, w, h] = safe;
  const number = Math.round(h * (headline ? 0.4 : 0.6));
  return page(width, height, `
    .copy{position:absolute;left:${x}px;top:${y}px;width:${w}px;text-align:center}
    .headline{font-weight:600;font-size:${Math.round(h * 0.17)}px;letter-spacing:-0.03em;line-height:1.05;margin-bottom:${Math.round(h * 0.07)}px}
    .number{font-weight:200;font-size:${number}px;line-height:1;letter-spacing:-0.06em}
    .shape{position:absolute;left:0;bottom:0}
  `, `
    <div class="shape">${shape({ width, height: Math.round((height - (y + h * 0.7)) / 0.95), gap: width * 0.004, radius: width * 0.007, scale: 1.45, focus: 0.5 })}</div>
    <div class="copy">${headline ? `<div class="headline">${headline}</div>` : ''}<div class="number mono">2:19</div></div>`);
}

/// One App Store screenshot: words above, the real screen below, running off the bottom edge.
export function screenshot({ width, height, title, detail, capture, ratio }) {
  const phone = Math.round(width * 0.82), bezel = Math.round(width * 0.012);
  return page(width, height, `
    .words{position:absolute;left:${width * 0.09}px;right:${width * 0.09}px;top:${height * 0.052}px;text-align:center}
    h1{font-weight:600;font-size:${width * 0.083}px;line-height:1.08;letter-spacing:-0.032em;text-wrap:balance}
    p{margin-top:${width * 0.026}px;font-size:${width * 0.037}px;line-height:1.38;color:${color.inkMuted};text-wrap:balance;letter-spacing:-0.01em}
    .phone{position:absolute;left:${(width - phone) / 2}px;top:${height * 0.232}px;width:${phone}px;padding:${bezel}px;background:#050506;border-radius:${phone * 0.155}px;box-shadow:0 0 0 ${width * 0.0025}px #3A3A40, 0 ${width * 0.03}px ${width * 0.12}px rgba(0,0,0,.7)}
    .phone img{display:block;width:100%;aspect-ratio:${ratio};border-radius:${phone * 0.143}px}
  `, `<div class="words"><h1>${title}</h1><p>${detail}</p></div><div class="phone"><img src="captures/${capture}"></div>`);
}

/// A title between clips in the app preview, or its last frame.
export function card({ width, height, title, detail, icon }) {
  return page(width, height, `
    .words{position:absolute;left:72px;right:72px;top:${height * 0.3}px}
    h1{font-weight:600;font-size:118px;line-height:1.02;letter-spacing:-0.035em;white-space:pre-line}
    p{margin-top:36px;font-size:40px;line-height:1.4;color:${color.inkMuted};white-space:pre-line}
    .icon{width:176px;margin-bottom:44px;display:block}
    .shape{position:absolute;left:0;bottom:0}
  `, `<div class="words">${icon ? `<img class="icon" src="${icon}">` : ''}<h1>${title}</h1>${detail ? `<p>${detail}</p>` : ''}</div>
     <div class="shape">${shape({ width, height: height * 0.3, gap: 6, radius: 12, scale: 1.6, focus: 0.56 })}</div>`);
}
