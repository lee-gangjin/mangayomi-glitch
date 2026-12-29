#!/bin/sh
set -eu
directory=$1
base=${2%/}
name=$3
obtainium=$(jq -nr --arg base "$base" '
  {id: "com.kodjodevf.mangayomi.glitch", url: ($base + "/latest.json"), author: "", name: "Mangayomi Glitch", preferredApkIndex: 0,
   additionalSettings: ({customLinkFilterRegex: "-android-[^/]*\\.apk$",
                         versionSource: "regex", installedVersionMatch: "name",
                         versionExtractionRegEx: "-v([^/]+)-android-[^/]*\\.apk$", matchGroupToUse: "$1"} | tojson),
   overrideSource: "HTML"}
  | "https://apps.obtainium.imranr.dev/redirect?r=obtainium://app/" + (tojson | @uri)')
host=${base#https://}; host=${host#http://}
altstore_source="$base/altstore.json"
published=$(date -u +%Y-%m-%d)

label() {
  case "$1" in
    *-android-universal.apk) echo "Android · APK" ;;
    *-android-arm64-v8a.apk) echo "Android · arm64-v8a" ;;
    *-android-armeabi-v7a.apk) echo "Android · armeabi-v7a" ;;
    *-android-*.apk) echo "Android · ${1##*-android-}" ;;
    *-ios-unsigned.ipa) echo "iOS · IPA" ;;
    *-macos.dmg) echo "macOS · DMG" ;;
    *-windows-x64.zip) echo "Windows · x64" ;;
    *-linux-x86_64.AppImage) echo "Linux · AppImage" ;;
    *) echo "$1" ;;
  esac
}
human() { awk -v b="$1" 'BEGIN { if (b >= 1073741824) printf "%.1f GB", b/1073741824; else if (b >= 1048576) printf "%.0f MB", b/1048576; else printf "%.0f KB", b/1024 }'; }

{
cat <<HEAD
<!doctype html>
<html lang="ko">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>Mangayomi Glitch $name</title>
<link rel="icon" href="icon.png">
<script>
  var _paq = window._paq = window._paq || [];
  _paq.push(['trackPageView']);
  _paq.push(['enableLinkTracking']);
  (function() {
    var u="https://check.espr.cloud/";
    _paq.push(['setTrackerUrl', u+'matomo.php']);
    _paq.push(['setSiteId', '8']);
    var d=document, g=d.createElement('script'), s=d.getElementsByTagName('script')[0];
    g.async=true; g.src=u+'matomo.js'; s.parentNode.insertBefore(g,s);
  })();
</script>
HEAD
cat <<'STYLE'
<style>
  :root {
    --bg: #eef1f7; --bg-a: #ffd1dc; --bg-b: #c7e3ff; --bg-c: #e3d6ff;
    --text: #15181f; --muted: #5a6170; --accent: #e5355a;
    --glass: rgba(255,255,255,.55); --glass-border: rgba(255,255,255,.75); --glass-hi: rgba(255,255,255,.9);
    --row: rgba(255,255,255,.45); --row-hover: rgba(255,255,255,.8); --shadow: 0 20px 50px rgba(30,40,70,.12);
  }
  @media (prefers-color-scheme: dark) {
    :root {
      --bg: #0f1117; --bg-a: #4a1d2c; --bg-b: #16304d; --bg-c: #2b2050;
      --text: #f2f3f7; --muted: #a3a9b8; --accent: #ff6b86;
      --glass: rgba(255,255,255,.07); --glass-border: rgba(255,255,255,.16); --glass-hi: rgba(255,255,255,.22);
      --row: rgba(255,255,255,.05); --row-hover: rgba(255,255,255,.12); --shadow: 0 20px 50px rgba(0,0,0,.45);
    }
  }
  * { box-sizing: border-box; }
  html, body { margin: 0; min-height: 100%; }
  body {
    font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", Roboto, "Apple SD Gothic Neo", "Noto Sans KR", sans-serif;
    color: var(--text); background: var(--bg); line-height: 1.5; -webkit-font-smoothing: antialiased; overflow-x: hidden;
  }
  .blobs { position: fixed; inset: 0; z-index: -1; overflow: hidden; filter: blur(70px); opacity: .9; }
  .blobs span { position: absolute; border-radius: 50%; }
  .blobs span:nth-child(1) { width: 55vmax; height: 55vmax; left: -15vmax; top: -20vmax; background: var(--bg-a); }
  .blobs span:nth-child(2) { width: 50vmax; height: 50vmax; right: -15vmax; top: 10vmax; background: var(--bg-b); }
  .blobs span:nth-child(3) { width: 45vmax; height: 45vmax; left: 20vmax; bottom: -25vmax; background: var(--bg-c); }
  main { max-width: 920px; margin: 0 auto; padding: clamp(24px, 5vw, 56px) 16px 48px; }
  header { display: flex; align-items: center; gap: 16px; margin-bottom: clamp(20px, 4vw, 36px); }
  header img { width: 72px; height: 72px; border-radius: 20px; box-shadow: var(--shadow); }
  header h1 { margin: 0; font-size: clamp(22px, 4.5vw, 32px); letter-spacing: -.02em; }
  header p { margin: 4px 0 0; color: var(--muted); font-size: 14px; }
  header code { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 13px; color: var(--accent); }
  .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 300px), 1fr)); gap: 16px; }
  .card {
    position: relative; padding: 20px; border-radius: 24px; border: 1px solid var(--glass-border);
    background: var(--glass); backdrop-filter: blur(24px) saturate(170%); -webkit-backdrop-filter: blur(24px) saturate(170%);
    box-shadow: var(--shadow), inset 0 1px 0 var(--glass-hi);
  }
  .grid > * { min-width: 0; }
  .card.wide { grid-column: 1 / -1; }
  .card h2 { margin: 0 0 12px; font-size: 15px; font-weight: 600; letter-spacing: .02em; text-transform: uppercase; color: var(--muted); }
  .list { display: flex; flex-direction: column; gap: 8px; }
  .row {
    display: flex; align-items: center; gap: 12px; padding: 12px 14px; border-radius: 16px; background: var(--row);
    text-decoration: none; color: inherit; transition: background .15s, transform .15s;
  }
  .row:hover { background: var(--row-hover); transform: translateY(-1px); }
  .row { min-width: 0; }
  .row .t { flex: 1; min-width: 0; }
  .row .t b { display: block; font-weight: 600; font-size: 15px; }
  .row .t small { display: block; color: var(--muted); font-size: 12px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .row .s { color: var(--muted); font-size: 13px; flex: none; font-variant-numeric: tabular-nums; }
  .buttons { display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 200px), 1fr)); gap: 10px; }
  .btn {
    display: flex; flex-direction: column; align-items: flex-start; gap: 2px; padding: 14px 16px; border-radius: 18px;
    background: var(--row); border: 1px solid var(--glass-border); text-decoration: none; color: inherit; transition: background .15s, transform .15s;
  }
  .btn:hover { background: var(--row-hover); transform: translateY(-1px); }
  .btn b { font-size: 15px; }
  .btn small { color: var(--muted); font-size: 12px; }
  footer { margin-top: 28px; text-align: center; color: var(--muted); font-size: 12px; }
  footer a { color: inherit; }
</style>
</head>
<body>
<div class="blobs" aria-hidden="true"><span></span><span></span><span></span></div>
<main>
STYLE
cat <<HEAD
<header>
  <img src="icon.png" alt="">
  <div>
    <h1>Mangayomi Glitch</h1>
    <p><code>$name</code> · $published</p>
  </div>
</header>
<div class="grid">
<section class="card wide">
  <h2>다운로드</h2>
  <div class="list">
HEAD
for f in $(ls "$directory" | grep -e '\.apk$' -e '\.ipa$' -e '\.dmg$' -e '-windows-x64\.zip$' -e '\.AppImage$' | sort); do
  size=$(wc -c < "$directory/$f" | tr -d ' ')
  printf '    <a class="row" href="%s" download><span class="t"><b>%s</b><small>%s</small></span><span class="s">%s</span></a>\n' \
    "$f" "$(label "$f")" "$f" "$(human "$size")"
done
cat <<HEAD
  </div>
</section>
<section class="card">
  <h2>앱 스토어에 추가</h2>
  <div class="buttons">
    <a class="btn" href="$obtainium"><b>Obtainium</b><small>Android</small></a>
    <a class="btn" href="altstore://source?url=$altstore_source"><b>AltStore</b><small>iOS</small></a>
    <a class="btn" href="feather://source/$base/feather.json"><b>Feather</b><small>iOS</small></a>
    <a class="btn" href="sidestore://source?url=$altstore_source"><b>SideStore</b><small>iOS</small></a>
  </div>
</section>
<section class="card">
  <h2>Livesync 서버</h2>
  <div class="list">
    <a class="row" href="livesync-server/compose.yaml" download><span class="t"><b>compose.yaml</b><small>Docker Compose 샘플</small></span></a>
    <a class="row" href="livesync-server/.env" download=".env"><span class="t"><b>.env</b><small>환경 변수 샘플</small></span></a>
  </div>
</section>
</div>
<footer><a href="latest.json">latest.json</a> · <a href="altstore.json">altstore.json</a> · <a href="feather.json">feather.json</a></footer>
</main>
</body>
</html>
HEAD
} > "$directory/index.html"
