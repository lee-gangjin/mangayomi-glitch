class DefaultExtension extends MProvider {
  async getVideoList() {
    const origin = "https://media-b.example";
    const body = '#EXTM3U\n#EXT-X-TARGETDURATION:3\n#EXTINF:3,\nchunk.ts\n#EXT-X-ENDLIST\n';
    const videos = [];
    for (const quality of [360, 720]) {
      const originalUrl = `${origin}/${quality}/index.m3u8`;
      const url = await createHlsPlaylistUrl(originalUrl, [{url: originalUrl, body}], {
        [origin]: {"User-Agent": "Synthetic extension B"}
      });
      videos.push({url, originalUrl, quality: `${quality}p`, subtitles: [
        {file: "https://text-b.example/sub.ass", label: "English", headers: {Referer: "https://reader-b.example/"}}
      ]});
    }
    return videos;
  }
}
