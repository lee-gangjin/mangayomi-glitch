package eu.kanade.tachiyomi.source.model;
public interface SManga {
 Companion Companion = new Companion();
 void setUrl(String url);
 void setTitle(String title);
 class Companion { public SManga create() { return null; } }
}
