import QtQuick
import Quickshell.Io

// Optional on-demand weather via Open-Meteo (HTTPS only, 30-min cache,
// strict timeouts & size caps). Fetches ONLY after Weather tab is opened.
Item {
  id: root

  property bool ready: false
  property bool loading: false
  property string error: ""
  property string place: ""
  property real tempC: 0
  property real feelsC: 0
  property int humidity: 0
  property real windKmh: 0
  property int code: 0
  property bool isDay: true
  property var hours: []       // [{hour, tempC, code}]
  property var days: []        // [{label, hiC, loC, code}]
  property real _fetchedAt: 0

  function iconFor(wmo, day) {
    if (wmo === 0) return day ? "󰖙" : "󰖔"
    if (wmo <= 2) return day ? "󰖕" : "󰼱"
    if (wmo === 3) return "󰖐"
    if (wmo === 45 || wmo === 48) return "󰖑"
    if ((wmo >= 51 && wmo <= 67) || (wmo >= 80 && wmo <= 82)) return "󰖗"
    if ((wmo >= 71 && wmo <= 77) || wmo === 85 || wmo === 86) return "󰖘"
    if (wmo >= 95) return "󰖓"
    return "󰖐"
  }

  function descFor(wmo) {
    if (wmo === 0) return "Clear sky"
    if (wmo === 1) return "Mainly clear"
    if (wmo === 2) return "Partly cloudy"
    if (wmo === 3) return "Overcast"
    if (wmo === 45 || wmo === 48) return "Foggy"
    if (wmo >= 51 && wmo <= 57) return "Drizzle"
    if (wmo >= 61 && wmo <= 67) return "Rain"
    if (wmo >= 71 && wmo <= 77) return "Snow"
    if (wmo >= 80 && wmo <= 82) return "Rain showers"
    if (wmo === 85 || wmo === 86) return "Snow showers"
    if (wmo >= 95) return "Thunderstorm"
    return "Cloudy"
  }

  function ensureFresh(force) {
    var now = Date.now()
    if (!force && ready && (now - _fetchedAt) < 30 * 60 * 1000) return
    if (wxProc.running) return
    loading = true
    error = ""
    wxProc.running = true
  }

  readonly property string _py: [
    "import datetime, json, urllib.request",
    "def get_json(url):",
    "    req = urllib.request.Request(url, headers={'User-Agent': 'AnikCaelestiaBar/1.0'})",
    "    with urllib.request.urlopen(req, timeout=8) as r:",
    "        return json.loads(r.read(262144).decode('utf-8', 'replace'))",
    "try:",
    "    geo = get_json('https://ipwho.is/?fields=success,city,latitude,longitude')",
    "    if not geo.get('success'): raise RuntimeError('geo')",
    "    lat, lon = float(geo['latitude']), float(geo['longitude'])",
    "    place = str(geo.get('city') or 'Local')[:40]",
    "    url = f'https://api.open-meteo.com/v1/forecast?latitude={lat:.4f}&longitude={lon:.4f}&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m,is_day&hourly=temperature_2m,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=5'",
    "    d = get_json(url)",
    "    cur = d['current']",
    "    now_iso = cur.get('time', '')[:13]",
    "    ht = d['hourly']['time']",
    "    idx = 0",
    "    for i, t in enumerate(ht):",
    "        if t[:13] >= now_iso: idx = i; break",
    "    hours = []",
    "    for i in range(idx, min(idx + 6, len(ht))):",
    "        hours.append({'hour': ht[i][11:13], 'tempC': round(float(d['hourly']['temperature_2m'][i])), 'code': int(d['hourly']['weather_code'][i])})",
    "    days = []",
    "    dt = d['daily']['time']",
    "    for i in range(min(5, len(dt))):",
    "        wd = datetime.date.fromisoformat(dt[i]).strftime('%a')",
    "        days.append({'label': 'Today' if i == 0 else wd, 'hiC': round(float(d['daily']['temperature_2m_max'][i])), 'loC': round(float(d['daily']['temperature_2m_min'][i])), 'code': int(d['daily']['weather_code'][i])})",
    "    print(json.dumps({'ok': True, 'place': place, 'tempC': round(float(cur['temperature_2m'])), 'feelsC': round(float(cur['apparent_temperature'])), 'humidity': int(cur['relative_humidity_2m']), 'windKmh': round(float(cur['wind_speed_10m'])), 'code': int(cur['weather_code']), 'isDay': int(cur.get('is_day', 1)) == 1, 'hours': hours, 'days': days}))",
    "except Exception:",
    "    print(json.dumps({'ok': False}))"
  ].join("\n")

  Process {
    id: wxProc
    command: ["python3", "-c", root._py]
    stdout: StdioCollector {
      onStreamFinished: {
        root.loading = false
        try {
          var d = JSON.parse(text)
          if (!d.ok) {
            root.error = "Unable to reach weather service"
            return
          }
          root.place = String(d.place || "Local")
          root.tempC = Number(d.tempC || 0)
          root.feelsC = Number(d.feelsC || 0)
          root.humidity = Number(d.humidity || 0)
          root.windKmh = Number(d.windKmh || 0)
          root.code = Number(d.code || 0)
          root.isDay = !!d.isDay
          root.hours = Array.isArray(d.hours) ? d.hours.slice(0, 6) : []
          root.days = Array.isArray(d.days) ? d.days.slice(0, 5) : []
          root.ready = true
          root._fetchedAt = Date.now()
        } catch (e) {
          root.error = "Weather parse error"
        }
      }
    }
  }
}
