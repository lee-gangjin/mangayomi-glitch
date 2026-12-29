package fixture;
import okhttp3.*;
import eu.kanade.tachiyomi.source.online.HttpSource;
public class Cached extends HttpSource {
 public String getName() { return "Cache fixture"; }
 public String getLang() { return "en"; }
 public long getId() { return 2L; }
 public String getBaseUrl() { return "https://example.org"; }
 public boolean getSupportsLatest() { return false; }
 public Headers.Builder headersBuilder() throws java.io.IOException {
  android.app.Application app = (android.app.Application) uy.kohesive.injekt.InjektKt.getInjekt();
  OkHttpClient client = getClient().newBuilder().cache(new Cache(new java.io.File(app.getCacheDir(), "http"), 1048576L)).build();
  Request request = new Request.Builder().url("https://example.org/list").build();
  return new Headers.Builder().add("body", client.newCall(request).execute().body().string());
 }
}
