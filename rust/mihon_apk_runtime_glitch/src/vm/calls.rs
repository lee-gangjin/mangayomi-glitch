use super::*;

impl Vm<'_> {
    pub(super) fn builtin(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        match &*m.class {
            c if c.ends_with("Exception;") => self.lang(m, args, depth),
            "Ljava/lang/Object;" => self.common(m, args, depth),
            c if c.starts_with('[') => self.common(m, args, depth),
            "Ljava/lang/Throwable;" => self.lang(m, args, depth),
            c if c.starts_with("Lkotlin/text/Regex") => self.patterns(m, args, depth),
            c if c.starts_with("Lkotlin/text/Match") => self.patterns(m, args, depth),
            c if c.starts_with("Ljava/util/regex/") => self.patterns(m, args, depth),
            c if c.starts_with("Lkotlin/text/") => self.kotlin_text(m, args, depth),
            c if c.starts_with("Ljava/lang/String") => self.strings(m, args, depth),
            "Ljava/lang/CharSequence;"
            | "Ljava/lang/Appendable;"
            | "Ljava/text/Normalizer;"
            | "Ljava/text/Collator;" => self.strings(m, args, depth),
            c if c.starts_with("Ljava/nio/charset/") => self.strings(m, args, depth),
            c if c.starts_with("Landroid/text/") => self.strings(m, args, depth),
            "Landroid/util/Base64;"
            | "Ljava/util/Base64;"
            | "Ljava/util/Base64$Decoder;"
            | "Ljava/util/Base64$Encoder;"
            | "Lkotlin/io/encoding/Base64;"
            | "Lkotlin/io/encoding/Base64$Default;"
            | "Ljava/net/URLEncoder;"
            | "Ljava/net/URLDecoder;" => self.strings(m, args, depth),
            c if c.starts_with("Lkotlin/time/") => self.dates(m, args, depth),
            "Ljava/text/NumberFormat;" => self.numbers(m, args, depth),
            c if c.starts_with("Ljava/text/") => self.dates(m, args, depth),
            "Ljava/util/Date;"
            | "Ljava/util/Calendar;"
            | "Ljava/util/TimeZone;"
            | "Ljava/util/concurrent/TimeUnit;"
            | "Landroid/os/SystemClock;" => self.dates(m, args, depth),
            c if c.starts_with("Ljava/util/Locale") => self.dates(m, args, depth),
            "Landroid/os/LocaleList;" => self.dates(m, args, depth),
            c if c.starts_with("Ljava/util/concurrent/atomic/") => self.numbers(m, args, depth),
            "Lkotlin/coroutines/jvm/internal/Boxing;"
            | "Ljava/lang/Integer;"
            | "Ljava/lang/Long;"
            | "Ljava/lang/Float;"
            | "Ljava/lang/Double;"
            | "Ljava/lang/Byte;"
            | "Ljava/lang/Boolean;"
            | "Ljava/lang/Character;"
            | "Ljava/lang/Number;"
            | "Ljava/lang/Math;" => self.numbers(m, args, depth),
            c if c.starts_with("Lkotlin/math/") => self.numbers(m, args, depth),
            c if c.starts_with("Ljava/math/") => self.numbers(m, args, depth),
            "Ljava/security/MessageDigest;" | "Ljava/security/SecureRandom;" => {
                self.numbers(m, args, depth)
            }
            c if c.starts_with("Ljava/security/") => self.crypto(m, args, depth),
            c if c.starts_with("Ljavax/crypto/") => self.crypto(m, args, depth),
            "Ljava/util/UUID;" | "Lkotlin/random/Random$Default;" => self.numbers(m, args, depth),
            "Ljava/util/PropertyResourceBundle;" | "Ljava/util/ResourceBundle;" => {
                self.lang(m, args, depth)
            }
            c if c.starts_with("Lkotlinx/coroutines/") => self.coroutines(m, args, depth),
            c if c.starts_with("Lkotlin/coroutines/") => self.coroutines(m, args, depth),
            c if c.starts_with("Ljava/util/concurrent/locks/") => self.coroutines(m, args, depth),
            "Ljava/util/concurrent/CountDownLatch;"
            | "Ljava/util/concurrent/Executors;"
            | "Ljava/util/concurrent/Executor;"
            | "Ljava/util/concurrent/ExecutorService;"
            | "Ljava/util/concurrent/FutureTask;"
            | "Ljava/util/concurrent/Future;" => self.coroutines(m, args, depth),
            "Ljava/lang/Thread;" | "Landroid/os/Handler;" | "Landroid/os/Looper;" => {
                self.coroutines(m, args, depth)
            }
            c if c.starts_with("Lkotlin/Result") => self.coroutines(m, args, depth),
            c if c.starts_with("Lkotlin/Lazy") => self.coroutines(m, args, depth),
            "Lkotlin/collections/MapsKt;"
            | "Ljava/util/Map;"
            | "Ljava/util/Map$Entry;"
            | "Ljava/util/AbstractMap;"
            | "Ljava/util/SortedMap;"
            | "Ljava/util/HashMap;"
            | "Ljava/util/LinkedHashMap;"
            | "Ljava/util/concurrent/ConcurrentHashMap;"
            | "Ljava/util/concurrent/ConcurrentMap;"
            | "Landroid/util/LruCache;"
            | "Lkotlinx/serialization/json/JsonObject;" => self.maps(m, args, depth),
            "Lkotlinx/serialization/json/JsonArray;"
            | "Lkotlin/collections/ArrayDeque;"
            | "Lkotlin/collections/CharIterator;"
            | "Lkotlin/collections/IntIterator;" => self.collections(m, args, depth),
            c if c.starts_with("Lkotlin/collections/") => self.kotlin_collections(m, args, depth),
            c if c.starts_with("Lkotlin/sequences/") => self.kotlin_collections(m, args, depth),
            c if c.starts_with("Lkotlin/ranges/") => self.collections(m, args, depth),
            "Lkotlin/internal/ProgressionUtilKt;" => self.collections(m, args, depth),
            c if c.starts_with("Lkotlin/comparisons/") => self.collections(m, args, depth),
            "Lkotlin/Pair;" | "Lkotlin/Triple;" | "Lkotlin/TuplesKt;" => {
                self.collections(m, args, depth)
            }
            // One thread runs a call, so a list or a set that copies on write is a plain one.
            c @ ("Ljava/util/concurrent/CopyOnWriteArrayList;"
            | "Ljava/util/concurrent/CopyOnWriteArraySet;") => {
                let plain = if c.ends_with("List;") {
                    "Ljava/util/ArrayList;"
                } else {
                    "Ljava/util/LinkedHashSet;"
                };
                if let ("<init>", Some(made)) = (&*m.name, args.first()) {
                    self.edit(made)?.class = self.name(plain);
                }
                self.collections(&m.under(plain), args, depth)
            }
            c if c.starts_with("Ljava/util/logging/") => self.lang(m, args, depth),
            "Ljava/util/StringTokenizer;" => match self.java_io(m, args, depth)? {
                Some(value) => Ok(value),
                None => self.common(m, args, depth),
            },
            c if c.starts_with("Ljava/util/") => self.collections(m, args, depth),
            "Ljava/lang/Iterable;" | "Ljava/lang/Comparable;" => self.collections(m, args, depth),
            c if c.starts_with("Lkotlinx/serialization/") => self.json(m, args, depth),
            c if c.starts_with("Lokhttp3/") => self.web(m, args, depth),
            "Lokio/Okio;" | "Lcom/squareup/zstd/okio/OkioZstd;" => self.lang(m, args, depth),
            c if c.starts_with("Lokio/") => self.web(m, args, depth),
            c if c.starts_with("Lorg/jsoup/") => self.web(m, args, depth),
            c if c.starts_with("Ljava/net/") => self.web(m, args, depth),
            c if c.starts_with("Landroid/net/") => self.web(m, args, depth),
            c if c.starts_with("Landroid/webkit/") => self.web(m, args, depth),
            c if c.starts_with("Ljava/lang/") => self.lang(m, args, depth),
            c if c.starts_with("Lkotlin/jvm/") => self.lang(m, args, depth),
            c if c.starts_with("Lkotlin/reflect/") => self.lang(m, args, depth),
            c if c.starts_with("Lkotlin/enums/") => self.lang(m, args, depth),
            c if c.starts_with("Lkotlin/io/") => self.lang(m, args, depth),
            c if c.starts_with("Ljava/io/") => self.lang(m, args, depth),
            "Lkotlin/NoWhenBranchMatchedException;" => self.lang(m, args, depth),
            c if c.starts_with("Leu/kanade/tachiyomi/animesource/model/AnimeFilter") => {
                self.source_filters(m, args, depth)
            }
            c if c.starts_with("Leu/kanade/tachiyomi/source/model/Filter") => {
                self.source_filters(m, args, depth)
            }
            c if c.starts_with("Leu/kanade/tachiyomi/animesource/model/") => {
                self.source_models(m, args, depth)
            }
            c if c.starts_with("Leu/kanade/tachiyomi/source/model/") => {
                self.source_models(m, args, depth)
            }
            c if c.starts_with("Landroid") => self.android(m, args, depth),
            _ => self.extension(m, args, depth),
        }
    }
}
