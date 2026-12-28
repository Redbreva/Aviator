// The shaders are in shaders.js. The game's sounds are made at this rate.
export const rate = 22050;
export const room = 0;          // no reverb
export const volume = 1;

// = is right rudder, as on the Mac, though the shared page has it as F12.
const EQUAL = 24;
let down = false;
for (const type of ['keydown', 'keyup']) addEventListener(type, e => {
  const game = window.webGame?.game;
  if (!game || e.code !== 'Equal') return;
  if (type === 'keyup') { if (down) game.game_key(EQUAL, 0, 0); down = false; return; }
  if (e.metaKey || e.ctrlKey || e.altKey) return;
  e.preventDefault();
  e.stopImmediatePropagation();
  down = true;
  game.game_key(EQUAL, e.repeat ? 2 : 1, 0);
}, true);
