import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MISSIONS = [json.loads(p.read_text(encoding="utf-8")) for p in sorted((ROOT / "data/missions").glob("*.json"))]
VEHICLES = [json.loads(p.read_text(encoding="utf-8")) for p in sorted((ROOT / "data/vehicles").glob("*.json"))]

html = f"""<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <title>GTA District Sim — v0.1 Data Preview</title>
  <style>
    body {{ font-family: -apple-system, BlinkMacSystemFont, sans-serif; background: #0f172a; color: #e2e8f0; margin: 0; padding: 20px; }}
    .layout {{ display: grid; grid-template-columns: 1fr 340px; gap: 20px; max-width: 1200px; margin: 0 auto; }}
    canvas {{ background: #1e293b; border: 1px solid #334155; border-radius: 10px; width: 100%; height: 540px; }}
    .panel {{ background: #1e293b; border: 1px solid #334155; border-radius: 10px; padding: 16px; }}
    select, button {{ width: 100%; padding: 8px 10px; margin-top: 8px; border-radius: 6px; border: 1px solid #475569; background: #0f172a; color: #f8fafc; }}
    button {{ background: #2563eb; border-color: #3b82f6; font-weight: 600; cursor: pointer; }}
    .stat {{ margin-top: 12px; font-size: 14px; line-height: 1.5; }}
    .legend span {{ display: inline-block; margin-right: 12px; font-size: 13px; }}
  </style>
</head>
<body>
  <div class="layout">
    <div>
      <canvas id="map" width="800" height="540"></canvas>
      <div class="legend" style="margin-top: 8px;">
        <span>● Start Pos</span>
        <span>◆ Vehicle / Objective</span>
        <span>◎ Drop-Off Radius</span>
      </div>
    </div>
    <div class="panel">
      <h2 style="margin-top:0;">v0.1 Mission & Vehicle Preview</h2>
      <label>Mission</label>
      <select id="missionSelect"></select>
      <label>Vehicle</label>
      <select id="vehicleSelect"></select>
      <button id="simBtn">Step Objective</button>
      <div class="stat" id="info"></div>
    </div>
  </div>
  <script>
    const missions = {json.dumps(MISSIONS)};
    const vehicles = {json.dumps(VEHICLES)};
    const mSel = document.getElementById("missionSelect");
    const vSel = document.getElementById("vehicleSelect");
    const info = document.getElementById("info");
    const canvas = document.getElementById("map");
    const ctx = canvas.getContext("2d");
    let stepIdx = 0;

    missions.forEach((m, i) => {{
      const opt = document.createElement("option");
      opt.value = i;
      opt.textContent = `${{m.mission_id}} — ${{m.title}}`;
      mSel.appendChild(opt);
    }});
    vehicles.forEach((v, i) => {{
      const opt = document.createElement("option");
      opt.value = i;
      opt.textContent = `${{v.display_name}} (${{v.class}})`;
      vSel.appendChild(opt);
    }});

    function toCanvas(x, z) {{
      return [canvas.width / 2 + x * 1.4, canvas.height / 2 + z * 1.1];
    }}

    function render() {{
      const m = missions[mSel.value];
      const v = vehicles[vSel.value];
      const obj = m.objectives[stepIdx] || m.objectives[0];
      ctx.clearRect(0, 0, canvas.width, canvas.height);

      ctx.strokeStyle = "#334155";
      ctx.lineWidth = 1;
      for (let x = 0; x <= canvas.width; x += 50) {{ ctx.beginPath(); ctx.moveTo(x, 0); ctx.lineTo(x, canvas.height); ctx.stroke(); }}
      for (let y = 0; y <= canvas.height; y += 50) {{ ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(canvas.width, y); ctx.stroke(); }}

      const [sx, sy] = toCanvas(m.start_pos[0], m.start_pos[2]);
      ctx.fillStyle = "#38bdf8";
      ctx.beginPath(); ctx.arc(sx, sy, 7, 0, Math.PI * 2); ctx.fill();
      ctx.fillText("Start", sx + 10, sy + 4);

      m.objectives.forEach((o, idx) => {{
        const [ox, oy] = toCanvas(o.target_pos[0], o.target_pos[2]);
        ctx.strokeStyle = idx === stepIdx ? "#facc15" : "#94a3b8";
        ctx.lineWidth = idx === stepIdx ? 2.5 : 1.5;
        ctx.beginPath(); ctx.arc(ox, oy, Math.max(10, o.radius_m * 1.2), 0, Math.PI * 2); ctx.stroke();
        ctx.fillStyle = idx === stepIdx ? "#facc15" : "#cbd5e1";
        ctx.fillText(`${{idx + 1}}. ${{o.type}}`, ox + 10, oy - 6);
      }});

      info.innerHTML = `
        <strong>Reward:</strong> $${{m.reward_cash}} | <strong>Max Wanted:</strong> ${{m.max_wanted_tier}}<br/>
        <strong>Active Step [${{stepIdx + 1}}/${{m.objectives.length}}]:</strong> ${{obj.step_id}} (${{obj.type}})<br/>
        <strong>Vehicle:</strong> ${{v.display_name}} — ${{v.mass_kg}} kg, ${{v.max_speed_mps}} m/s, cam ${{v.camera_distance_m}}m
      `;
    }}

    mSel.onchange = () => {{ stepIdx = 0; render(); }};
    vSel.onchange = render;
    document.getElementById("simBtn").onclick = () => {{
      const m = missions[mSel.value];
      stepIdx = (stepIdx + 1) % m.objectives.length;
      render();
    }};
    render();
  </script>
</body>
</html>
"""
out = ROOT / "exports/preview_demo.html"
out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(html, encoding="utf-8")
print(f"[OK] Wrote preview demo to {out}")
