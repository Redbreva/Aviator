// What the shared browser test (BBCGameKit/Web/test.mjs) needs to know about this game.
const COMMAND_P = "document.body.dispatchEvent(new KeyboardEvent('keydown', { code: 'KeyP', key: 'p', metaKey: true, bubbles: true, cancelable: true }))";
export default {
  // x is how far the stick has been held over. The mouse only presses the strip, and a controller works as soon as it is plugged in.
  stepRight: 1, stickRight: 1, mouse: false, stickAlone: true, padKey: false,
  hiRes: ['hiresMode', 'b:1'],               // the setting that keeps the Hi-Res picture
  titlePages: false, numberKeys: [],
  steady: 'webGame.game.test_set(0, 0)',     // on the runway
  keysSteady: true,
  rumble: 'webGame.game.test_set(1, 0); webGame.game.test_set(3, 0)',        // landing without wheels
  pause: COMMAND_P, resume: ['KeyP', 'p'],
  loud: 'webGame.game.test_set(0, 0);', noise: [17, 116],                    // T starts the engine
  goHome: async ({ js, sleep }) => { await js('webGame.game.test_set(2, 0)'); await sleep(100); },
  async play({ js, key, tap, check, sleep, shoot, open }) {
    const is = n => js('webGame.game.test_state(' + n + ')'), set = (n, v) => js('webGame.game.test_set(' + n + ',' + v + ')');
    const picture = async name => { await js('window.testHold = true'); await shoot(name); await js('window.testHold = false'); };
    const held = async (code, k, which) => { await key(code, k, true); await sleep(250); const v = await is(which); await key(code, k, false); await sleep(100); return v; };
    // The title page's keys, and starting without firing the guns
    await set(2, 0); await tap('F6', 'F6'); check('F6 on the title page shows the controls', (await is(15)) === 1); await tap('F8', 'F8'); check('F8 the briefing', (await is(15)) === 2);
    await tap('Escape', 'Escape'); check('Escape goes back', (await is(15)) === 0); await tap('F2', 'F2'); check('F2 does nothing there', (await is(8)) === 0);
    await key('Space', ' ', true); await sleep(400); await key('Space', ' ', false); check('Space starts a flight', (await is(4)) === 1); check('without starting The Theme', (await is(16)) === 0);
    await tap('Escape', 'Escape'); check('Escape opens the title page', (await is(4)) === 0); await tap('F1', 'F1'); check('F1 starts a flight', (await is(4)) === 1);
    // The switches, by letter, function key and the digit that stands in for it
    for (const [name, which, on, ...ways] of [['engine', 8, 1, ['KeyT', 't'], ['F2', 'F2'], ['Digit2', '2']], ['flaps', 10, 1, ['KeyF', 'f'], ['F4', 'F4'], ['Digit4', '4']], ['brakes', 11, 0, ['KeyB', 'b'], ['F5', 'F5'], ['Digit5', '5']]])
      for (const [code, k] of ways) { await set(0, 0); await tap(code, k); check(k + ' works the ' + name, (await is(which)) === on); }
    await set(0, 0); await tap('KeyU', 'u'); check('U leaves the gear down on the ground', (await is(9)) === 1);
    // The stick, the rudder and the throttle
    for (const [code, k, which, way, name] of [['Comma', ',', 18, 1, 'the comma lifts the nose'], ['ArrowDown', 'ArrowDown', 18, 1, 'and the down arrow'], ['KeyL', 'l', 18, -1, 'L lowers it'], ['ArrowUp', 'ArrowUp', 18, -1, 'and the up arrow'],
      ['Semicolon', ';', 19, 1, '; is right rudder'], ['Quote', "'", 19, 1, "' too"], ['Equal', '=', 19, 1, 'and ='], ['KeyA', 'a', 19, -1, 'A is left']]) { const v = await held(code, k, which); check(name, v * way > 0, String(v)); }
    check('= is not F12', (await is(5)) === 0); const kept = await is(19);
    await js('(() => { const g = webGame.game; g.game_modifiers(1, 0, 0); g.game_key(13, 1, 87); g.game_key(13, 0, 0); })()'); await sleep(150); await js('webGame.game.game_modifiers(0, 0, 0)'); check('Shift and W centre it', kept !== 0 && (await is(19)) === 0);
    await tap('KeyT', 't'); const t0 = await is(12); const t1 = await held('KeyE', 'e', 12); check('E opens the throttle', t1 > t0, t0 + ' to ' + t1); const t2 = await held('KeyW', 'w', 12); check('W closes it', t2 < t1, t1 + ' to ' + t2);
    // Taking off by hand
    await set(0, 0); await tap('KeyT', 't'); await tap('KeyB', 'b'); await key('KeyE', 'e', true); for (let i = 0; i < 40 && (await is(2)) < 105; i++) await sleep(250); await key('KeyE', 'e', false);
    const speed = await is(2); await key('Comma', ',', true); await sleep(900); await key('Comma', ',', false); await sleep(1500);
    check('it takes off', (await is(1)) > 5 && (await is(4)) === 1, Math.round(speed) + ' mph, ' + await is(1) + ' feet'); await tap('KeyU', 'u'); check('U raises the gear', (await is(9)) === 0); await picture('taken_off');
    // The windows
    await set(1, 0); await picture('bridge');
    for (const [n, name] of [[1, 'left'], [2, 'right'], [3, 'rear']]) { await tap('Tab', 'Tab'); check('Tab looks ' + name, (await is(14)) === n); await picture('view_' + name); } await tap('Tab', 'Tab');
    await set(1, 1); await picture('town'); await set(1, 2); await picture('high');
    await tap('KeyG', 'g'); check('G hides the gunsight', (await is(17)) === 0); await tap('KeyG', 'g');
    for (const n of [1, 2]) { await tap('KeyO', 'o'); check('O changes the monitor', (await is(20)) === n); await picture('monitor_' + n); } await tap('KeyO', 'o');
    // The chase view
    await set(1, 0); await tap('KeyC', 'c'); check('C shows the chase view', (await is(24)) === 1); await sleep(600); await picture('chase');
    await tap('F12', 'F12'); await tap('KeyC', 'c'); check('which the BBC display has not', (await is(5)) === 2 && (await is(24)) === 1); await picture('chase_bbc'); await tap('F12', 'F12');
    await set(0, 0); await sleep(300); await picture('chase_runway');
    await tap('F11', 'F11'); check('F11 gives the BBC frame rate', (await is(13)) === 13); await tap('F11', 'F11'); check('and 60 again', (await is(13)) === 60);
    // The Theme
    await set(0, 0); await tap('Space', ' '); check('Space on the runway starts The Theme', (await is(16)) === 1 && (await is(3)) === 8, await is(3) + ' aliens'); await tap('F8', 'F8'); check('F8 calls it off', (await is(16)) === 0);
    await set(1, 1); await tap('F8', 'F8'); check('and starts it', (await is(16)) === 1); await key('Space', ' ', true); await sleep(300); await picture('firing'); await key('Space', ' ', false);
    // Without a controller, F7 says so; Shift and F7 change the stick
    const s0 = await is(22); await js('(() => { const g = webGame.game; g.game_modifiers(1, 0, 0); g.game_key(98, 1, 0); g.game_key(98, 0, 0); })()'); await sleep(150); await js('webGame.game.game_modifiers(0, 0, 0)'); check('Shift and F7 change the stick', (await is(22)) === (s0 + 1) % 3);
    // A crash, and the best score kept
    await set(1, 0); const best = await is(21), points = best + 777; await set(4, points); await set(3, 0); await sleep(400); check('landing without wheels is a crash', (await is(4)) === 3); await picture('crash');
    check('the score is the best', (await is(21)) >= points, 'now ' + await is(21)); await tap('Space', ' '); check('Space starts again', (await is(4)) === 1 && (await is(0)) === 0); await tap('KeyT', 't'); await tap('KeyR', 'r'); check('R starts again too', (await is(8)) === 0);
    const now = await is(21); await open(); await js('window.testHold = false'); await sleep(200); check('the best is there after a reload', (await is(21)) === now, 'best ' + await is(21));
    check('and the stick', (await is(22)) === (s0 + 1) % 3);
    check('and the chase view', (await is(24)) === 1); await set(0, 0); await tap('KeyC', 'c'); check('C hides it', (await is(24)) === 0);
    check('the browser does not see Command and P', (await js(COMMAND_P)) === false);
    await js(this.steady);
  },
  // Every frame of the forty minutes: flying about from three places, firing, crashing, looking round and changing the display.
  keepGoing: `if (g.test_state(4) === 3) press(49);
    if (i % 900 === 0) { g.test_set(i % 3600 === 2700 ? 0 : 1, i / 900 % 3); soak.games++; }
    if (i % 1800 === 40) press(100);
    if (i % 60 === 30) g.game_key(49, 1, 32); if (i % 60 === 50) g.game_key(49, 0, 0);
    if (i % 200 === 20) { const k = [124, 125, 123, 126, 41, 0][i / 200 % 6 | 0]; g.game_key(k, 1, 0); soak.held = k; }
    if (i % 200 === 90 && soak.held !== undefined) g.game_key(soak.held, 0, 0);
    if (i % 330 === 100) press([17, 3, 11, 32, 48, 5, 31][i / 330 % 7 | 0]);
    if (i % 5000 === 2500) press(111);
    if (i % 7000 === 3500) press(103);
    if (i % 2300 === 1200) press(8);        // the chase view`,
};
