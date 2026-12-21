import QtQuick
import Quickshell.Io

// Optional on-demand synced lyrics via LRCLIB (HTTPS only, fixed endpoint,
// strict timeout and response cap, argv-passed metadata — zero shell interpolation).
// Cached in memory per track; fetched ONLY while Media tab is open.
Item {
  id: root

  property bool active: false
  property string title: ""
  property string artist: ""
  property real durationSec: 0

  property var lines: []        // [{time: sec, text: "..."}]
  property bool synced: true
  property string status: ""    // "", "loading", "none", "error"
  property string _lastKey: ""
  property var _cache: ({})
  property var _cacheOrder: []

  readonly property string trackKey: (artist + "\t" + title).trim().toLowerCase()

  function currentLineIndex(posSec) {
    if (!synced || !lines || lines.length === 0) return -1
    var idx = -1
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].time <= posSec + 0.15) idx = i
      else break
    }
    return idx
  }

  function requestFetch() {
    if (!active || !title) return
    var k = trackKey
    if (k === _lastKey && (lines.length > 0 || status === "loading" || status === "none")) return
    _lastKey = k
    if (_cache[k] !== undefined) {
      var cached = _cache[k]
      lines = cached.lines
      synced = cached.synced
      status = lines.length > 0 ? "" : "none"
      return
    }
    lines = []
    synced = true
    status = "loading"
    if (fetchProc.running) fetchProc.running = false
    fetchProc.command = [
      "python3", "-c", root._py,
      title.slice(0, 160),
      artist.slice(0, 160),
      String(Math.round(durationSec || 0))
    ]
    fetchProc.running = true
  }

  readonly property string _py: [
    "import json, re, sys, urllib.parse, urllib.request",
    "title, artist = sys.argv[1].strip(), sys.argv[2].strip()",
    "dur = int(sys.argv[3]) if len(sys.argv) > 3 and sys.argv[3].isdigit() else 0",
    "def clean_title(raw):",
    "    s = raw.strip()",
    "    s = re.sub(r'\\s*[\\(\\[](?:[^)\\]]*?\\b(?:official|lyric(?:s|al)?|video|audio|music\\s*video|mv|hd|4k|hq|visualizer|remaster(?:ed)?|live|version|full\\s*(?:song|video|audio)|explicit|clean|kbps|feat\\.?|ft\\.?)\\b[^)\\]]*)[\\)\\]]', '', s, flags=re.I)",
    "    s = re.sub(r'\\s*[-\\u2013\\u2014|]\\s*(?:official|lyric(?:s|al)?|video|audio|music\\s*video|mv|hd|4k|visualizer|full\\s*(?:song|video|audio))\\b.*$', '', s, flags=re.I)",
    "    return re.sub(r'[\\s\\-\\u2013\\u2014|:]+$', '', s).strip() or raw.strip()",
    "def norm_words(s):",
    "    return set(re.findall(r'[a-z0-9]+', (s or '').lower()))",
    "def parse_lrc(raw):",
    "    out = []",
    "    for row in (raw or '').splitlines()[:600]:",
    "        m = re.match(r'^\\[(\\d{1,2}):(\\d{2})(?:\\.(\\d{1,3}))?\\](.*)$', row.strip())",
    "        if not m: continue",
    "        mm, ss = int(m.group(1)), int(m.group(2))",
    "        frac = (m.group(3) or '0').ljust(3, '0')[:3]",
    "        t = mm * 60 + ss + int(frac) / 1000.0",
    "        txt = m.group(4).strip()[:200]",
    "        if txt: out.append({'time': round(t, 2), 'text': txt})",
    "    return out",
    "def parse_plain(raw):",
    "    return [{'time': -1, 'text': r.strip()[:200]} for r in (raw or '').splitlines()[:300] if r.strip()]",
    "def api_json(url):",
    "    req = urllib.request.Request(url, headers={'User-Agent': 'AnikCaelestiaBar/1.0'})",
    "    with urllib.request.urlopen(req, timeout=5) as resp:",
    "        return json.loads(resp.read(262144).decode('utf-8', 'replace'))",
    "def emit(item):",
    "    synced_lines = parse_lrc(item.get('syncedLyrics') or '')",
    "    if synced_lines:",
    "        print(json.dumps({'ok': True, 'synced': True, 'lines': synced_lines}))",
    "        return True",
    "    plain_lines = parse_plain(item.get('plainLyrics') or '')",
    "    if plain_lines:",
    "        print(json.dumps({'ok': True, 'synced': False, 'lines': plain_lines}))",
    "        return True",
    "    return False",
    "ct = clean_title(title)",
    "parts = [p.strip() for p in re.split(r'\\s+[-\\u2013\\u2014|]\\s+', ct, maxsplit=1) if p.strip()]",
    "cands = [(ct, artist)]",
    "if len(parts) == 2:",
    "    cands.extend([(parts[0], parts[1]), (parts[1], parts[0])])",
    "for tc, ac in cands:",
    "    if not tc: continue",
    "    p = {'track_name': tc}",
    "    if ac: p['artist_name'] = ac",
    "    if dur > 10: p['duration'] = str(dur)",
    "    try:",
    "        d = api_json('https://lrclib.net/api/get?' + urllib.parse.urlencode(p))",
    "        if isinstance(d, dict) and emit(d): sys.exit(0)",
    "    except Exception:",
    "        pass",
    "queries = [f'{parts[0]} {parts[1]}', parts[0]] if len(parts) == 2 else ([f'{ct} {artist}'.strip(), ct] if artist else [ct])",
    "seen, results = set(), []",
    "for q in queries:",
    "    if not q: continue",
    "    try:",
    "        arr = api_json('https://lrclib.net/api/search?' + urllib.parse.urlencode({'q': q}))",
    "        if isinstance(arr, list):",
    "            for it in arr:",
    "                if isinstance(it, dict) and it.get('id') not in seen:",
    "                    seen.add(it.get('id'))",
    "                    results.append(it)",
    "    except Exception:",
    "        pass",
    "    if len(results) >= 15: break",
    "tw_sets = [norm_words(parts[0]), norm_words(parts[1])] if len(parts) == 2 else [norm_words(ct)]",
    "aw = norm_words(artist) | (norm_words(parts[1]) | norm_words(parts[0]) if len(parts) == 2 else set())",
    "best, best_score = None, -10**9",
    "for it in results:",
    "    has_s = bool((it.get('syncedLyrics') or '').strip())",
    "    has_p = bool((it.get('plainLyrics') or '').strip())",
    "    if not (has_s or has_p): continue",
    "    itt, ita = norm_words(it.get('trackName')), norm_words(it.get('artistName'))",
    "    to = max((len(tw & itt) / max(1, len(tw)) for tw in tw_sets if tw), default=0)",
    "    if to < 0.5: continue",
    "    ao = (len(aw & ita) / max(1, len(ita))) if (aw and ita) else 0",
    "    sc = to * 40 + ao * 25 + (30 if has_s else 0)",
    "    itd = float(it.get('duration') or 0)",
    "    if dur > 10 and itd > 0:",
    "        diff = abs(itd - dur)",
    "        sc += 40 if diff <= 3 else (20 if diff <= 8 else (-40 if diff > 30 else 0))",
    "    if sc > best_score: best_score, best = sc, it",
    "if best and emit(best): sys.exit(0)",
    "print(json.dumps({'ok': True, 'synced': True, 'lines': []}))"
  ].join("\n")

  Process {
    id: fetchProc
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(text)
          var k = root._lastKey
          var arr = Array.isArray(d.lines) ? d.lines : []
          var isSynced = d.synced !== false
          root.lines = arr
          root.synced = isSynced
          root.status = arr.length > 0 ? "" : "none"
          if (d.ok) {
            var nextCache = Object.assign({}, root._cache)
            nextCache[k] = { synced: isSynced, lines: arr }
            var order = root._cacheOrder.slice()
            order.push(k)
            while (order.length > 20) {
              var old = order.shift()
              delete nextCache[old]
            }
            root._cache = nextCache
            root._cacheOrder = order
          }
        } catch (e) {
          root.lines = []
          root.synced = true
          root.status = "error"
        }
      }
    }
  }

  onActiveChanged: if (active) requestFetch()
  onTrackKeyChanged: if (active) requestFetch()
}
