import Foundation

/// Embedded, zero-dependency HTML/CSS/JS live debugger UI served by `pocketdmg serve`.
enum WebUI {
    static let indexHTML: String = #"""
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>pocketdmg — Swift Game Boy (DMG-01) Emulator & Debugger</title>
  <style>
    :root {
      --bg: #0f1115;
      --panel: #171a21;
      --border: #262b36;
      --text: #e6e9ef;
      --muted: #8b93a7;
      --accent: #9bbc0f;
      --accent-dim: #306230;
      --danger: #e06c75;
    }
    * { box-sizing: border-box; margin: 0; padding: 0; }
    body {
      font-family: ui-sans-serif, -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
      background: var(--bg);
      color: var(--text);
      min-height: 100vh;
      display: flex;
      flex-direction: column;
      align-items: center;
      padding: 24px;
      gap: 20px;
    }
    header {
      width: 100%;
      max-width: 1080px;
      display: flex;
      justify-content: space-between;
      align-items: center;
      border-bottom: 1px solid var(--border);
      padding-bottom: 14px;
    }
    header h1 { font-size: 20px; font-weight: 700; letter-spacing: -0.02em; }
    header h1 span { color: var(--accent); }
    .meta { font-size: 13px; color: var(--muted); }
    main {
      width: 100%;
      max-width: 1080px;
      display: grid;
      grid-template-columns: 380px 1fr;
      gap: 20px;
    }
    .card {
      background: var(--panel);
      border: 1px solid var(--border);
      border-radius: 14px;
      padding: 18px;
      display: flex;
      flex-direction: column;
      gap: 14px;
    }
    .bezel {
      background: #2b2f3a;
      border-radius: 12px 12px 28px 12px;
      padding: 18px;
      box-shadow: inset 0 2px 6px rgba(0,0,0,0.45);
      display: flex;
      flex-direction: column;
      align-items: center;
      gap: 10px;
    }
    canvas#lcd {
      width: 320px;
      height: 288px;
      image-rendering: pixelated;
      border: 3px solid #0f380f;
      background: #9bbc0f;
      border-radius: 4px;
    }
    .bezel-label {
      width: 100%;
      display: flex;
      justify-content: space-between;
      font-size: 10px;
      letter-spacing: 0.12em;
      color: #a9b1c2;
      text-transform: uppercase;
    }
    .controls, .row {
      display: flex;
      gap: 8px;
      flex-wrap: wrap;
      align-items: center;
    }
    button, select {
      background: #232834;
      color: var(--text);
      border: 1px solid var(--border);
      border-radius: 8px;
      padding: 7px 12px;
      font-size: 13px;
      cursor: pointer;
    }
    button:hover { border-color: var(--accent); }
    button.primary {
      background: var(--accent-dim);
      border-color: var(--accent);
      color: #f4fce3;
      font-weight: 600;
    }
    .regs {
      display: grid;
      grid-template-columns: repeat(4, 1fr);
      gap: 8px;
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
      font-size: 13px;
    }
    .reg {
      background: #11141a;
      border: 1px solid var(--border);
      border-radius: 8px;
      padding: 8px 10px;
      display: flex;
      justify-content: space-between;
    }
    .reg span:first-child { color: var(--muted); }
    .flags {
      display: flex;
      gap: 8px;
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
      font-size: 12px;
    }
    .flag {
      padding: 4px 10px;
      border-radius: 6px;
      background: #11141a;
      border: 1px solid var(--border);
      color: var(--muted);
    }
    .flag.on {
      background: var(--accent-dim);
      border-color: var(--accent);
      color: #f4fce3;
    }
    pre#disasm {
      background: #11141a;
      border: 1px solid var(--border);
      border-radius: 8px;
      padding: 12px;
      font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
      font-size: 12px;
      line-height: 1.55;
      color: #c9d1d9;
      overflow-x: auto;
      max-height: 260px;
    }
    h2 {
      font-size: 13px;
      text-transform: uppercase;
      letter-spacing: 0.08em;
      color: var(--muted);
    }
  </style>
</head>
<body>
  <header>
    <h1><span>pocket</span>dmg</h1>
    <div class="meta" id="status">DMG-01 • Ready</div>
  </header>

  <main>
    <section class="card">
      <div class="bezel">
        <div class="bezel-label"><span>DOT MATRIX WITH STEREO SOUND</span><span>BATTERY ●</span></div>
        <canvas id="lcd" width="160" height="144"></canvas>
      </div>
      <div class="controls">
        <button class="primary" id="btnToggle">Pause</button>
        <button id="btnStep">Step Frame</button>
        <button id="btnReset">Reset</button>
      </div>
      <div class="row">
        <select id="demoSelect">
          <option value="starfield">Demo: Starfield Runner</option>
          <option value="waves">Demo: Tile Waves</option>
        </select>
        <select id="paletteSelect">
          <option value="dmg-classic">DMG Classic</option>
          <option value="pocket">Pocket Gray</option>
          <option value="amber">Amber</option>
          <option value="midnight">Midnight</option>
        </select>
      </div>
    </section>

    <section class="card">
      <h2>CPU Registers (Sharp SM83)</h2>
      <div class="regs" id="regs"></div>
      <div class="flags" id="flags"></div>
      <h2>Live Disassembly</h2>
      <pre id="disasm">Loading…</pre>
    </section>
  </main>

  <script>
    const canvas = document.getElementById('lcd');
    const ctx = canvas.getContext('2d');
    const imgData = ctx.createImageData(160, 144);
    let running = true;

    const hex = (v, n) => '$' + v.toString(16).toUpperCase().padStart(n, '0');

    async function refresh(step = 0) {
      const palette = document.getElementById('paletteSelect').value;
      const res = await fetch(`/api/state?step=${step}&palette=${palette}`);
      const data = await res.json();

      const bytes = Uint8Array.from(atob(data.rgbBase64), c => c.charCodeAt(0));
      for (let i = 0, j = 0; i < bytes.length; i += 3, j += 4) {
        imgData.data[j] = bytes[i];
        imgData.data[j + 1] = bytes[i + 1];
        imgData.data[j + 2] = bytes[i + 2];
        imgData.data[j + 3] = 255;
      }
      ctx.putImageData(imgData, 0, 0);

      document.getElementById('status').textContent =
        `${data.cartridge.title} • ${data.cartridge.mbcType} • Frame ${data.frameCount} • ${data.cycles} cycles`;

      const r = data.registers;
      document.getElementById('regs').innerHTML = [
        ['A', hex(r.a, 2)], ['F', hex(r.f, 2)], ['B', hex(r.b, 2)], ['C', hex(r.c, 2)],
        ['D', hex(r.d, 2)], ['E', hex(r.e, 2)], ['H', hex(r.h, 2)], ['L', hex(r.l, 2)],
        ['SP', hex(r.sp, 4)], ['PC', hex(r.pc, 4)], ['IME', r.ime ? 'ON' : 'OFF'], ['HALT', r.halted ? 'YES' : 'NO']
      ].map(([k, v]) => `<div class="reg"><span>${k}</span><span>${v}</span></div>`).join('');

      document.getElementById('flags').innerHTML = [
        ['Z', (r.f & 0x80) !== 0],
        ['N', (r.f & 0x40) !== 0],
        ['H', (r.f & 0x20) !== 0],
        ['C', (r.f & 0x10) !== 0]
      ].map(([k, on]) => `<div class="flag ${on ? 'on' : ''}">${k}: ${on ? 1 : 0}</div>`).join('');

      document.getElementById('disasm').textContent = data.disasm
        .map(d => `${d.address === r.pc ? '>' : ' '} ${hex(d.address, 4)}  ${d.bytes.map(b => b.toString(16).toUpperCase().padStart(2, '0')).join(' ').padEnd(9)} ${d.mnemonic}`)
        .join('\n');
    }

    document.getElementById('btnToggle').onclick = () => {
      running = !running;
      document.getElementById('btnToggle').textContent = running ? 'Pause' : 'Run';
    };
    document.getElementById('btnStep').onclick = () => refresh(1);
    document.getElementById('btnReset').onclick = async () => {
      await fetch('/api/reset', { method: 'POST' });
      refresh(1);
    };
    document.getElementById('demoSelect').onchange = async (e) => {
      await fetch(`/api/load?demo=${e.target.value}`, { method: 'POST' });
      refresh(1);
    };

    async function loop() {
      if (running) await refresh(1);
      setTimeout(loop, 50);
    }
    loop();
  </script>
</body>
</html>
"""#
}
