class DefaultExtension extends MProvider {
  constructor() {
    super();
    this.progress = {isRead: false, lastPageRead: "0"};
  }
  async getDetail(url) {
    return {
      name: "Reading API example",
      link: url,
      chapters: [{name: "Chapter 1", url: "/book/1", ...this.progress}]
    };
  }
  async setReadProgress(chapterUrl, progress) {
    if (chapterUrl !== "/book/1") throw Error("Unknown chapter");
    if (typeof progress.read !== "boolean" ||
        !Number.isSafeInteger(progress.page) || progress.page < 0 ||
        !Number.isSafeInteger(progress.pages) || progress.pages < 0 ||
        (progress.pages > 0 && progress.page > progress.pages) ||
        (progress.reset !== undefined && progress.reset !== true) ||
        (progress.reset && progress.read)) throw Error("Invalid progress");
    await Promise.resolve();
    if (progress.reset) {
      this.progress = {isRead: false, lastPageRead: "0"};
      return;
    }
    if (!progress.read && progress.page === 0) return;
    this.progress = {
      isRead: progress.read,
      lastPageRead: String(progress.page),
      readAt: String(Date.now())
    };
  }
}
