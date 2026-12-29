package fixture;
import android.webkit.CookieManager;
import eu.kanade.tachiyomi.source.model.MangasPage;
import eu.kanade.tachiyomi.source.model.SManga;
import eu.kanade.tachiyomi.source.online.HttpSource;
public class Cookies extends HttpSource {
 public String getName() { return "Cookie fixture"; }
 public String getLang() { return "en"; }
 public long getId() { return 1L; }
 public String getBaseUrl() { return "https://example.org"; }
 public boolean getSupportsLatest() { return false; }
 private String read(String url) {
  String text = CookieManager.getInstance().getCookie(url);
  return text == null ? "absent" : text;
 }
 public Object getPopularManga(int page, kotlin.coroutines.Continuation<? super MangasPage> done) {
  CookieManager jar = CookieManager.getInstance();
  String site = "https://example.org/";
  String before = read(site);
  okhttp3.HttpUrl address = new okhttp3.HttpUrl.Builder().scheme("https").host("example.org").build();
  java.util.List<okhttp3.Cookie> held = getClient().cookieJar().loadForRequest(address);
  String first = held.isEmpty() ? "absent" : held.get(0).value();
  jar.setCookie(site, "saved=1; Path=/; Max-Age=3600");
  jar.setCookie(site, "stale=; Max-Age=-1");
  jar.setCookie(site, "never=x; Path=/; Max-Age=0");
  jar.setCookie(site, "dated=x; Expires=Thu, 01 Jan 1970 00:00:00 GMT");
  jar.setCookie("https://elsewhere.net/", "planted=1");
  SManga seen = SManga.Companion.create();
  seen.setUrl("/seen");
  seen.setTitle(before + "|" + first + "|" + read(site) + "|" + read("https://elsewhere.net/"));
  java.util.ArrayList<SManga> list = new java.util.ArrayList<>();
  list.add(seen);
  return new MangasPage(list, false);
 }
}
