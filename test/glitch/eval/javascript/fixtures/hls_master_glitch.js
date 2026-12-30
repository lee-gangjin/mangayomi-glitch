class DefaultExtension extends MProvider {
  async getVideoList() {
    if (typeof createHlsPlaylistUrl !== "function") throw new Error("HLS input unavailable");
    if (typeof supportsHlsAudioDownload === "undefined" || !supportsHlsAudioDownload) throw new Error("HLS audio download unavailable");
    const base = "https://media-a.example/";
    const master = '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="English",URI="en.m3u8"\n#EXT-X-STREAM-INF:BANDWIDTH=100,AUDIO="audio"\nlow.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=200,AUDIO="audio"\nhigh.m3u8\n';
    const vod = '#EXTM3U\n#EXT-X-TARGETDURATION:2\n#EXTINF:2,\npart.ts\n#EXT-X-ENDLIST\n';
    const playlists = [
      {url: base + "master.m3u8", body: master},
      ...["low", "high", "en"].map(name => ({url: base + name + ".m3u8", body: vod}))
    ];
    const headers = {["https://media-a.example"]: {Referer: "https://reader-a.example/"}};
    const url = await createHlsPlaylistUrl(base + "master.m3u8", playlists, headers);
    return [{url, originalUrl: base + "master.m3u8", quality: "Auto", subtitles: [
      {file: "https://subs-a.example/en.ass", label: "English", headers: {Referer: "https://reader-a.example/"}}
    ]}];
  }
}
