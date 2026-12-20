// Key layouts, long-press variants and colourways. Shared by the keyboard view and the tests.

export const LAYOUTS = {
  qwerty: { name: 'QWERTY', rows: ['qwertyuiop', 'asdfghjkl', 'zxcvbnm'] },
  azerty: { name: 'AZERTY', rows: ['azertyuiop', 'qsdfghjklm', "wxcvbn'"] },
  qwertz: { name: 'QWERTZ', rows: ['qwertzuiop', 'asdfghjkl', 'yxcvbnm'] },
};

export const NUMBER_ROW = '1234567890';
export const NUMBERS = ['1234567890', '-/:;()€&@"', ".,?!'"];
export const SYMBOLS = ['[]{}#%^*+=', '_\\|~<>$£¥•', ".,?!'"];

// Hold a key to get these.
export const VARIANTS = {
  a: 'àâäæáã', c: 'ç', e: 'éèêë', i: 'îïí', n: 'ñ', o: 'ôöœóõ', s: 'ß', u: 'ùûüú', y: 'ÿ',
  "'": '’‘`', '"': '“”«»', '.': '…', '-': '–—', '?': '¿', '!': '¡', '€': '$£¥', '&': '§',
  0: '°', '/': '\\',
};

// Letter-key centres for a layout, in key widths. The live keyboard measures its own keys;
// this ideal version is for tests and for anything that runs before the first render.
export function idealCenters(layoutId, rowPitch = 1.3) {
  const centers = new Map();
  LAYOUTS[layoutId].rows.forEach((row, r) => {
    const offset = (10 - row.length) / 2;
    [...row].forEach((ch, i) => {
      if (/[a-z]/.test(ch)) centers.set(ch, [offset + i + 0.5, (r + 0.5) * rowPitch]);
    });
  });
  return centers;
}

// Colourways, named the way keycap sets are. "stock" follows the page's light or dark theme;
// the others bring their own colours. Each: board, key, key text, modifier key, modifier text, accent.
export const COLOURWAYS = {
  stock: { name: 'Stock' },
  nine: { name: '9009', board: '#cfc8b8', key: '#f1ecdf', ink: '#3b3a36', mod: '#a9b79f', modInk: '#2d382a', accent: '#c9546f' },
  laser: { name: 'Laser', board: '#1d1235', key: '#34205c', ink: '#f3e9ff', mod: '#4b2a7e', modInk: '#7ff3ff', accent: '#ff4fd8' },
  botanical: { name: 'Botanical', board: '#dfe6dc', key: '#fbfcf8', ink: '#27402f', mod: '#5e8a68', modInk: '#f6fbf4', accent: '#2f7a48' },
  carbon: { name: 'Carbon', board: '#232527', key: '#3a3d41', ink: '#f1f1ef', mod: '#2c2e31', modInk: '#ff9a3d', accent: '#ff8a1f' },
  oled: { name: 'OLED', board: '#000000', key: '#17181a', ink: '#f5f6f7', mod: '#0c0d0e', modInk: '#aeb4bd', accent: '#6d86ff' },
};
