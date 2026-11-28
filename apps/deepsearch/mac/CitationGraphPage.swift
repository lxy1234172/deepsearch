import Foundation

/// Data consumed by the embedded citation graph page. Relations must reference known papers;
/// the browser filters them to the active scope before building the payload.
struct CitationGraphPayload: Encodable {
  struct Paper: Encodable {
    let id: String
    let title: String
    let authors: [String]
    let year: String
  }

  struct Relation: Encodable {
    let kind: String
    let from: String
    let to: String
    let author: String
    let evidence: String
  }

  let dark: Bool
  let papers: [Paper]
  let relations: [Relation]
}

/// Builds the self-contained HTML page for the interactive citation graph.
/// The JSON payload is escaped for embedding inside a script element.
func citationGraphHTML(payload: CitationGraphPayload) throws -> String {
  let json = String(decoding: try JSONEncoder().encode(payload), as: UTF8.self)
    .replacingOccurrences(of: "<", with: "\\u003c")
  return graphPageTemplate.replacingOccurrences(of: "__DEEPSEARCH_GRAPH_PAYLOAD__", with: json)
}

private let graphPageTemplate = #"""
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<style>
:root {
  --canvas:#fdfdfe; --text:#1c1e26; --muted:#6b7280; --node:#345cce; --nodeText:#ffffff;
  --edge:#a3abc2; --shared:#c3c9d9; --tipBg:#ffffff; --tipBorder:#dfe3eb; --barBg:#f0f2f7;
}
body.dark {
  --canvas:#191b21; --text:#e8eaf1; --muted:#9aa0ae; --node:#a6baff; --nodeText:#161a28;
  --edge:#5a627a; --shared:#454b5c; --tipBg:#242730; --tipBorder:#3b404d; --barBg:#22252d;
}
* { box-sizing:border-box; }
html, body { margin:0; height:100%; overflow:hidden; }
body { font-family:-apple-system,'PingFang SC',sans-serif; background:var(--canvas); color:var(--text); }
#bar { position:fixed; top:0; left:0; right:0; height:42px; display:flex; align-items:center; gap:16px;
  padding:0 16px; background:var(--barBg); border-bottom:1px solid var(--tipBorder); font-size:12px; z-index:2; }
#bar label { display:flex; align-items:center; gap:5px; cursor:pointer; }
#legend { margin-left:auto; color:var(--muted); display:flex; gap:14px; }
.swatch { width:18px; height:0; border-top:2px solid var(--edge); display:inline-block; margin-right:5px; vertical-align:middle; }
.swatch.shared { border-top-style:dashed; border-top-color:var(--shared); }
#stage { position:absolute; top:42px; left:0; right:0; bottom:0; }
svg { width:100%; height:100%; display:block; cursor:grab; }
svg.panning { cursor:grabbing; }
.edge { fill:none; stroke:var(--edge); stroke-width:1.6; }
.edge.shared { stroke:var(--shared); stroke-dasharray:5 4; }
.edge.hit { stroke:transparent; stroke-width:12; }
.arrowhead { fill:var(--edge); }
text { user-select:none; -webkit-user-select:none; }
.node circle { fill:var(--node); stroke:var(--canvas); stroke-width:2; cursor:pointer; }
.node text { font-size:11px; fill:var(--text); text-anchor:middle; }
#tip { position:fixed; max-width:340px; padding:8px 11px; border-radius:9px; background:var(--tipBg);
  border:1px solid var(--tipBorder); box-shadow:0 6px 18px rgba(0,0,0,.14); font-size:12px; line-height:1.55;
  pointer-events:none; opacity:0; transition:opacity .12s; z-index:3; }
#tip .kind { color:var(--muted); }
#empty { position:absolute; inset:0; display:none; align-items:center; justify-content:center;
  color:var(--muted); font-size:14px; }
#notice { position:fixed; left:16px; bottom:12px; font-size:12px; color:var(--muted); z-index:2; }
</style>
</head>
<body>
<div id="bar">
  <label><input type="checkbox" id="sharedToggle"> 共同作者</label>
  <div id="legend">
    <span><span class="swatch"></span>引用（引用方 → 被引方）</span>
    <span><span class="swatch shared"></span>共同作者</span>
  </div>
</div>
<div id="stage"><svg id="svg"></svg><div id="empty"></div></div>
<div id="tip"></div>
<div id="notice"></div>
<script>
const payload = __DEEPSEARCH_GRAPH_PAYLOAD__;
const NS = 'http://www.w3.org/2000/svg';
const svg = document.getElementById('svg');
const tip = document.getElementById('tip');
const empty = document.getElementById('empty');
const notice = document.getElementById('notice');
document.body.classList.toggle('dark', payload.dark);

const nodes = payload.papers.map(p => ({ id: p.id, title: p.title, authors: p.authors, year: p.year, degree: 0, x: 0, y: 0, vx: 0, vy: 0 }));
const index = new Map(nodes.map((n, i) => [n.id, i]));
const links = [];
for (const r of payload.relations) {
  const a = index.get(r.from), b = index.get(r.to);
  if (a === undefined || b === undefined || a === b) continue;
  links.push({ source: a, target: b, kind: r.kind, author: r.author || '', evidence: r.evidence || '', shared: r.kind === 'shared_author', reverse: false, el: null, hit: null });
}
for (const l of links) {
  l.reverse = links.some(m => m !== l && m.source === l.target && m.target === l.source);
  nodes[l.source].degree += 1;
  nodes[l.target].degree += 1;
}

if (!nodes.length) {
  empty.style.display = 'flex';
  empty.textContent = '还没有可展示的论文';
} else if (!links.length) {
  notice.textContent = '文献库中还没有有证据支持的引用关系，图里只显示论文节点。';
} else if (!links.some(l => !l.shared)) {
  notice.textContent = '文献库中还没有引用关系，勾选「共同作者」查看共享作者的论文。';
}

svg.innerHTML = '<defs><marker id="arrow" viewBox="0 0 10 10" refX="10" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path class="arrowhead" d="M0,0L10,5L0,10z"/></marker></defs><g id="view"><g id="edgesG"></g><g id="nodesG"></g></g>';
const view = document.getElementById('view');
const edgesG = document.getElementById('edgesG');
const nodesG = document.getElementById('nodesG');

for (const l of links) {
  l.el = document.createElementNS(NS, 'path');
  l.el.setAttribute('class', 'edge' + (l.shared ? ' shared' : ''));
  if (!l.shared) l.el.setAttribute('marker-end', 'url(#arrow)');
  l.hit = document.createElementNS(NS, 'path');
  l.hit.setAttribute('class', 'edge hit');
  l.hit.addEventListener('pointerenter', e => showEdgeTip(l, e));
  l.hit.addEventListener('pointermove', e => moveTip(e));
  l.hit.addEventListener('pointerleave', hideTip);
  if (l.shared) {
    l.el.style.display = 'none';
    l.hit.style.display = 'none';
  }
  edgesG.appendChild(l.el);
  edgesG.appendChild(l.hit);
}

const R = Math.min(260, Math.max(90, nodes.length * 22));
nodes.forEach((n, i) => {
  const angle = (i / Math.max(nodes.length, 1)) * Math.PI * 2 - Math.PI / 2;
  n.x = Math.cos(angle) * R;
  n.y = Math.sin(angle) * R;
  n.el = document.createElementNS(NS, 'g');
  n.el.setAttribute('class', 'node');
  const circle = document.createElementNS(NS, 'circle');
  const radius = 6 + Math.min(4, n.degree);
  circle.setAttribute('r', String(radius));
  const label = document.createElementNS(NS, 'text');
  label.setAttribute('y', String(radius + 13));
  label.textContent = truncate(n.title, 24);
  n.el.appendChild(circle);
  n.el.appendChild(label);
  n.el.addEventListener('pointerenter', e => showNodeTip(n, e));
  n.el.addEventListener('pointermove', e => moveTip(e));
  n.el.addEventListener('pointerleave', hideTip);
  n.el.addEventListener('pointerdown', e => {
    if (e.button !== 0) return;
    e.stopPropagation();
    activeDrag = n;
    heat();
  });
  nodesG.appendChild(n.el);
});

let alpha = 1, running = false, fitted = false;
let activeDrag = null, activePan = null;
let tx = 0, ty = 0, k = 1;

svg.addEventListener('pointerdown', e => {
  if (e.button !== 0 || e.target.closest('.node')) return;
  const rect = svg.getBoundingClientRect();
  activePan = { px: e.clientX - rect.left - tx, py: e.clientY - rect.top - ty };
  svg.classList.add('panning');
});
window.addEventListener('pointermove', e => {
  if (activeDrag) {
    const rect = svg.getBoundingClientRect();
    activeDrag.x = (e.clientX - rect.left - tx) / k;
    activeDrag.y = (e.clientY - rect.top - ty) / k;
    heat();
    updatePositions();
  } else if (activePan) {
    const rect = svg.getBoundingClientRect();
    tx = e.clientX - rect.left - activePan.px;
    ty = e.clientY - rect.top - activePan.py;
    applyView();
  }
});
window.addEventListener('pointerup', () => {
  activeDrag = null;
  activePan = null;
  svg.classList.remove('panning');
});
svg.addEventListener('wheel', e => {
  e.preventDefault();
  const rect = svg.getBoundingClientRect();
  const px = e.clientX - rect.left, py = e.clientY - rect.top;
  const next = Math.min(4, Math.max(0.25, k * Math.exp(-e.deltaY * 0.0016)));
  tx = px - (px - tx) * (next / k);
  ty = py - (py - ty) * (next / k);
  k = next;
  applyView();
}, { passive: false });

document.getElementById('sharedToggle').addEventListener('change', e => {
  for (const l of links) {
    if (!l.shared) continue;
    l.el.style.display = e.target.checked ? '' : 'none';
    l.hit.style.display = e.target.checked ? '' : 'none';
  }
});

function heat() {
  alpha = Math.max(alpha, 0.45);
  if (!running) { running = true; requestAnimationFrame(step); }
}

function step() {
  if (alpha > 0.015 || activeDrag) {
    simulate();
    updatePositions();
    if (!fitted && alpha < 0.03 && !activeDrag) { fitted = true; fitView(); }
    requestAnimationFrame(step);
  } else {
    running = false;
  }
}

function simulate() {
  alpha += (0 - alpha) * 0.028;
  const repulse = 3200;
  for (let i = 0; i < nodes.length; i++) {
    for (let j = i + 1; j < nodes.length; j++) {
      const a = nodes[i], b = nodes[j];
      const dx = b.x - a.x, dy = b.y - a.y;
      const d2 = Math.max(dx * dx + dy * dy, 25);
      const d = Math.sqrt(d2);
      const f = repulse * alpha / d2;
      a.vx -= dx / d * f; a.vy -= dy / d * f;
      b.vx += dx / d * f; b.vy += dy / d * f;
    }
  }
  for (const l of links) {
    const s = nodes[l.source], t = nodes[l.target];
    const dx = t.x - s.x, dy = t.y - s.y;
    const d = Math.sqrt(dx * dx + dy * dy) || 1;
    const target = l.shared ? 120 : 150;
    const f = (d - target) / d * 0.05 * alpha;
    s.vx += dx * f; s.vy += dy * f;
    t.vx -= dx * f; t.vy -= dy * f;
  }
  for (const n of nodes) {
    n.vx += -n.x * 0.02 * alpha;
    n.vy += -n.y * 0.02 * alpha;
    if (n !== activeDrag) {
      n.vx = Math.max(-14, Math.min(14, n.vx * 0.86));
      n.vy = Math.max(-14, Math.min(14, n.vy * 0.86));
      n.x += n.vx;
      n.y += n.vy;
    }
  }
}

function nodeRadius(n) {
  return 6 + Math.min(4, n.degree);
}

// Ends stop at the node circles so arrowheads stay visible on top of them.
function linkPath(l) {
  const s = nodes[l.source], t = nodes[l.target];
  const dx = t.x - s.x, dy = t.y - s.y;
  const d = Math.sqrt(dx * dx + dy * dy) || 1;
  const ux = dx / d, uy = dy / d;
  const x1 = s.x + ux * (nodeRadius(s) + 2), y1 = s.y + uy * (nodeRadius(s) + 2);
  const x2 = t.x - ux * (nodeRadius(t) + 3), y2 = t.y - uy * (nodeRadius(t) + 3);
  if (!l.reverse) return 'M' + x1 + ',' + y1 + 'L' + x2 + ',' + y2;
  const cx = (x1 + x2) / 2 - dy / d * d * 0.16;
  const cy = (y1 + y2) / 2 + dx / d * d * 0.16;
  return 'M' + x1 + ',' + y1 + 'Q' + cx + ',' + cy + ' ' + x2 + ',' + y2;
}

function updatePositions() {
  for (const l of links) {
    const d = linkPath(l);
    l.el.setAttribute('d', d);
    l.hit.setAttribute('d', d);
  }
  for (const n of nodes) n.el.setAttribute('transform', 'translate(' + n.x + ',' + n.y + ')');
}

function applyView() {
  view.setAttribute('transform', 'translate(' + tx + ',' + ty + ') scale(' + k + ')');
}

function fitView() {
  if (!nodes.length) return;
  let minX = Infinity, maxX = -Infinity, minY = Infinity, maxY = -Infinity;
  for (const n of nodes) {
    minX = Math.min(minX, n.x - 130); maxX = Math.max(maxX, n.x + 130);
    minY = Math.min(minY, n.y - 40); maxY = Math.max(maxY, n.y + 40);
  }
  const rect = svg.getBoundingClientRect();
  if (rect.width < 2 || rect.height < 2) return;
  k = Math.min(1.4, Math.max(0.25, Math.min(rect.width / (maxX - minX), rect.height / (maxY - minY))));
  tx = rect.width / 2 - (minX + maxX) / 2 * k;
  ty = rect.height / 2 - (minY + maxY) / 2 * k;
  applyView();
}

function showNodeTip(n, e) {
  const meta = n.authors.join('、') + (n.year ? ' · ' + n.year : '');
  showTip('<strong>' + escapeHtml(n.title) + '</strong><br>' + escapeHtml(meta) + '<br><span class="kind">' + escapeHtml(n.id) + '</span>', e);
}

function showEdgeTip(l, e) {
  const s = nodes[l.source], t = nodes[l.target];
  const head = l.shared
    ? '<span class="kind">共同作者 · ' + escapeHtml(l.author) + '</span><br>'
    : '<span class="kind">引用关系（引用方 → 被引方）</span><br>';
  const body = '<strong>' + escapeHtml(s.title) + '</strong> → <strong>' + escapeHtml(t.title) + '</strong>';
  showTip(head + body + (l.evidence ? '<br>' + escapeHtml(l.evidence) : ''), e);
}

function showTip(html, e) {
  tip.innerHTML = html;
  tip.style.opacity = '1';
  moveTip(e);
}

function moveTip(e) {
  const pad = 14;
  const box = tip.getBoundingClientRect();
  let x = e.clientX + pad, y = e.clientY + pad;
  if (x + box.width > window.innerWidth - 8) x = e.clientX - box.width - pad;
  if (y + box.height > window.innerHeight - 8) y = e.clientY - box.height - pad;
  tip.style.left = x + 'px';
  tip.style.top = y + 'px';
}

function hideTip() { tip.style.opacity = '0'; }

function escapeHtml(s) {
  return s.replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

function truncate(s, n) {
  return s.length > n ? s.slice(0, n - 1) + '…' : s;
}

window.addEventListener('resize', () => { if (fitted) fitView(); });
fitView();
heat();
</script>
</body>
</html>
"""#
