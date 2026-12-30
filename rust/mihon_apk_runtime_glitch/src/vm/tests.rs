use super::*;
fn fixture<'a>(dex: &'a Program, cancel: &'a AtomicBool) -> Vm<'a> {
    Vm {
        bytes: 1024,
        ..Vm::idle(dex, cancel, 20)
    }
}
fn blank() -> Vm<'static> {
    fixture(
        Box::leak(Box::default()),
        Box::leak(Box::new(AtomicBool::new(false))),
    )
}
fn invoke(vm: &mut Vm<'_>, class: &str, method: &str, args: &[V]) -> Result<V> {
    vm.host(&Member::host(class, method), args, 0)
}

#[test]
fn date_builder_literals_and_fixed_width() -> Result<()> {
    let mut vm = blank();
    (vm.steps, vm.bytes) = (5000, 65536);
    let class = "Ljava/time/format/DateTimeFormatterBuilder;";
    let b = vm.alloc(class)?;
    invoke(&mut vm, class, "<init>", &[b.clone()])?;
    for s in ["", "a", "'", "b"] { invoke(&mut vm, class, "appendLiteral", &[b.clone(), S(s.into())])?; }
    let year = vm.constant("Ljava/time/temporal/ChronoField;", "YEAR")?;
    invoke(&mut vm, class, "appendValue", &[b.clone(), year, N(4)])?;
    invoke(&mut vm, class, "appendPattern", &[b.clone(), S("-MM-dd".into())])?;
    let fmt = invoke(&mut vm, class, "toFormatter", &[b])?;
    let date = invoke(&mut vm, "Ljava/time/LocalDate;", "parse", &[S("a'b2026-12-28".into()), fmt.clone()])?;
    assert_eq!(invoke(&mut vm, "Ljava/time/LocalDate;", "format", &[date,fmt.clone()])?, S("a'b2026-12-28".into()));
    assert!(invoke(&mut vm, "Ljava/time/LocalDate;", "parse", &[S("a'b26-12-28".into()), fmt]).is_err());
    Ok(())
}

#[test]
fn week_day_values_keep_enum_order_and_identity() -> Result<()> {
    let mut vm = blank();
    (vm.steps, vm.bytes) = (5000, 65536);
    let class = "Ljava/time/DayOfWeek;";
    let first = invoke(&mut vm,class,"values",&[])?;
    let second = invoke(&mut vm,class,"values",&[])?;
    assert_ne!(first,second);
    let values = vm.get(&first)?.items.clone();
    assert_eq!(values.len(),7);
    assert_eq!(values,vm.get(&second)?.items);
    assert_eq!(values[0],vm.constant(class,"MONDAY")?);
    for (i,value) in values.iter().enumerate() {
        assert_eq!(invoke(&mut vm,class,"ordinal",&[value.clone()])?,N(i as i64));
        assert_eq!(invoke(&mut vm,class,"getValue",&[value.clone()])?,N(i as i64+1));
    }
    Ok(())
}

#[test]
#[ignore = "requires MIHON_DC_CANDIDATE APK"]
fn candidate_goodtoon_dates() -> Result<()> {
    use sha2::{Digest, Sha256};
    let apk = std::fs::read(std::env::var("MIHON_DC_CANDIDATE")?)?;
    assert_eq!(format!("{:x}", Sha256::digest(&apk)), "8caea537ba54845fc80dc72435ee04752ace6109704f0000f4ed0d9343da94cd");
    let cancel = AtomicBool::new(false);
    let mut session = crate::Session::open(&apk, &cancel)?;
    println!("sources: {:?}", session.sources());
    let req = serde_json::json!({"sourceId":"760550510744678728","method":"getPopularManga","page":1});
    let error = session.request(&req, &cancel).unwrap_err();
    assert!(format!("{error:#}").contains("HTTP host required"));
    println!("follow-up: {error:#}");
    let mut vm = fixture(&session.dex, &cancel);
    vm.heap = session.heap;
    vm.statics = session.statics;
    vm.steps = 500000;
    vm.bytes = 8 << 20;
    let source = R(vm.heap.iter().position(|x| &*x.class == "Leu/kanade/tachiyomi/extension/ko/goodtoonwebtoontest/d;").context("Goodtoon delegate")?);
    for (text, expected) in [("00.01.01",946652400000), ("26.12.28",1798383600000), ("99.12.31",4102326000000), ("24.02.29",1709132400000), ("25.02.29",1740668400000), ("25.13.01",0), ("bad",0)] {
        let value = vm.call(&source, "q", &[S(text.into())])?;
        assert_eq!(value, N(expected));
        println!("date {text}: {value:?}");
    }
    Ok(())
}

fn reduced_date_case(
    field: &str,
    kind: &str,
    base: i64,
    width: i64,
    max: i64,
    text: &str,
) -> Result<String> {
    let mut vm = blank();
    (vm.steps, vm.bytes) = (5000, 65536);
    let builder = "Ljava/time/format/DateTimeFormatterBuilder;";
    let date = "Ljava/time/LocalDate;";
    let b = vm.alloc(builder)?;
    invoke(&mut vm, builder, "<init>", &[b.clone()])?;
    let field = vm.constant("Ljava/time/temporal/ChronoField;", field)?;
    let base = if kind == "date" {
        invoke(&mut vm, date, "of", &[N(base), N(1), N(1)])?
    } else {
        N(base)
    };
    let result = invoke(
        &mut vm,
        builder,
        "appendValueReduced",
        &[b.clone(), field, N(width), N(max), base],
    )?;
    assert_eq!(result, b);
    invoke(
        &mut vm,
        builder,
        "appendPattern",
        &[b.clone(), S("-MM-dd".into())],
    )?;
    let fmt = invoke(&mut vm, builder, "toFormatter", &[b])?;
    let value = invoke(&mut vm, date, "parse", &[S(text.into()), fmt.clone()])?;
    let iso = invoke(&mut vm, date, "toString", &[value.clone()])?;
    let formatted = invoke(&mut vm, date, "format", &[value, fmt])?;
    Ok(format!("{}|{}", iso.text()?, formatted.text()?))
}

#[test]
fn reduced_date_pivots_widths_and_errors() -> Result<()> {
    for kind in ["int", "date"] {
        for (base, width, max, text, expected) in [
            (1950, 2, 2, "49-01-02", "2049-01-02|49-01-02"),
            (1950, 2, 2, "50-01-02", "1950-01-02|50-01-02"),
            (2000, 2, 2, "99-12-31", "2099-12-31|99-12-31"),
            (1950, 2, 4, "1949-01-02", "1949-01-02|1949-01-02"),
            (1950, 2, 4, "049-01-02", "0049-01-02|49-01-02"),
            (1950, 2, 4, "49-02-29", "2049-02-28|49-02-28"),
            (-50, 2, 2, "49-01-02", "-0049-01-02|49-01-02"),
            (0, 2, 2, "49-01-02", "0051-01-02|51-01-02"),
        ] {
            assert_eq!(
                reduced_date_case("YEAR", kind, base, width, max, text)?,
                expected
            );
        }
    }
    for (width, max, base, text, class) in [
        (
            0,
            2,
            1950,
            "49-01-02",
            "Ljava/lang/IllegalArgumentException;",
        ),
        (
            3,
            2,
            1950,
            "49-01-02",
            "Ljava/lang/IllegalArgumentException;",
        ),
        (
            2,
            11,
            1950,
            "49-01-02",
            "Ljava/lang/IllegalArgumentException;",
        ),
        (2, 10, 1950, "49-01-02", "Ljava/time/DateTimeException;"),
        (
            2,
            2,
            1950,
            "+49-01-02",
            "Ljava/time/format/DateTimeParseException;",
        ),
        (
            2,
            2,
            1950,
            "4-01-02",
            "Ljava/time/format/DateTimeParseException;",
        ),
        (
            2,
            2,
            1950,
            "49-02-32",
            "Ljava/time/format/DateTimeParseException;",
        ),
    ] {
        let e = reduced_date_case("YEAR", "int", base, width, max, text).unwrap_err();
        assert_eq!(e.downcast_ref::<GuestException>().unwrap().class(), class);
    }
    let mut vm = blank();
    let mut member = Member::host(
        "Ljava/time/format/DateTimeFormatterBuilder;",
        "appendValueReduced",
    );
    member.shorty = Some("LLIIL".into());
    let e = vm
        .host(&member, &[N(0), N(0), N(2), N(2), N(0)], 0)
        .unwrap_err();
    assert_eq!(
        e.downcast_ref::<GuestException>().unwrap().class(),
        "Ljava/lang/NullPointerException;"
    );
    Ok(())
}

#[test]
fn reduced_date_composes_with_patterns_and_defaults() -> Result<()> {
    for (prefix, suffix, text) in [("", "MMdd", "490102"), ("'year='", "'-'MM'-'dd", "year=49-01-02"), ("MM-dd-", "", "01-02-49")] {
        let mut vm = blank();
        (vm.steps, vm.bytes) = (5000, 65536);
        let builder = "Ljava/time/format/DateTimeFormatterBuilder;";
        let b = vm.alloc(builder)?;
        invoke(&mut vm, builder, "<init>", &[b.clone()])?;
        invoke(&mut vm, builder, "appendPattern", &[b.clone(), S(prefix.into())])?;
        let field = vm.constant("Ljava/time/temporal/ChronoField;", "YEAR")?;
        invoke(&mut vm, builder, "appendValueReduced", &[b.clone(), field, N(2), N(4), N(1950)])?;
        invoke(&mut vm, builder, "appendPattern", &[b.clone(), S(suffix.into())])?;
        for name in ["HOUR_OF_DAY", "MINUTE_OF_HOUR", "SECOND_OF_MINUTE"] {
            let field = vm.constant("Ljava/time/temporal/ChronoField;", name)?;
            invoke(&mut vm, builder, "parseDefaulting", &[b.clone(), field, N(0), N(0)])?;
        }
        let fmt = invoke(&mut vm, builder, "toFormatter", &[b.clone()])?;
        invoke(&mut vm, builder, "appendPattern", &[b, S("'changed'".into())])?;
        let date = invoke(&mut vm, "Ljava/time/LocalDateTime;", "parse", &[S(text.into()), fmt.clone()])?;
        assert_eq!(invoke(&mut vm, "Ljava/time/LocalDateTime;", "getYear", &[date.clone()])?, N(2049));
        assert_eq!(invoke(&mut vm, "Ljava/time/LocalDateTime;", "format", &[date, fmt])?, S(text.into()));
    }
    Ok(())
}

#[test]
fn reduced_date_adjacent_fields_reserve_digits() -> Result<()> {
    let mut vm = blank();
    (vm.steps, vm.bytes) = (5000, 65536);
    let builder = "Ljava/time/format/DateTimeFormatterBuilder;";
    let b = vm.alloc(builder)?;
    invoke(&mut vm, builder, "<init>", &[b.clone()])?;
    for (name, width, max, base) in [("YEAR", 2, 4, 1950), ("MONTH_OF_YEAR", 2, 2, 1)] {
        let field = vm.constant("Ljava/time/temporal/ChronoField;", name)?;
        invoke(&mut vm, builder, "appendValueReduced", &[b.clone(), field, N(width), N(max), N(base)])?;
    }
    invoke(&mut vm, builder, "appendPattern", &[b.clone(), S("dd".into())])?;
    let fmt = invoke(&mut vm, builder, "toFormatter", &[b])?;
    let date = invoke(&mut vm, "Ljava/time/LocalDate;", "parse", &[S("490102".into()), fmt])?;
    assert_eq!(invoke(&mut vm, "Ljava/time/LocalDate;", "toString", &[date])?, S("2049-01-02".into()));
    Ok(())
}

#[test]
fn reduced_date_time_field_errors_are_deferred_and_catchable() -> Result<()> {
    let mut vm = blank();
    (vm.steps, vm.bytes) = (5000, 65536);
    let builder = "Ljava/time/format/DateTimeFormatterBuilder;";
    let b = vm.alloc(builder)?;
    invoke(&mut vm, builder, "<init>", &[b.clone()])?;
    let field = vm.constant("Ljava/time/temporal/ChronoField;", "HOUR_OF_DAY")?;
    let date = invoke(&mut vm, "Ljava/time/LocalDate;", "of", &[N(1950), N(1), N(1)])?;
    invoke(&mut vm, builder, "appendValueReduced", &[b.clone(), field, N(2), N(2), date.clone()])?;
    let fmt = invoke(&mut vm, builder, "toFormatter", &[b])?;
    let e = invoke(&mut vm, "Ljava/time/LocalDate;", "parse", &[S("12".into()), fmt.clone()]).unwrap_err();
    assert_eq!(e.downcast_ref::<GuestException>().unwrap().class(), "Ljava/time/format/DateTimeParseException;");
    let e = invoke(&mut vm, "Ljava/time/LocalDate;", "format", &[date, fmt]).unwrap_err();
    let class = e.downcast_ref::<GuestException>().unwrap().class();
    assert_eq!(class, "Ljava/time/temporal/UnsupportedTemporalTypeException;");
    assert!(vm.dex.derives(class, "Ljava/time/DateTimeException;"));
    Ok(())
}

#[test]
#[ignore = "requires MIHON_REDUCED_JVM output from tests/fixture/ReducedReference.java"]
fn reduced_date_matches_jvm() -> Result<()> {
    let data = std::fs::read_to_string(std::env::var("MIHON_REDUCED_JVM")?)?;
    let mut checked = 0;
    let mut outside_range = 0;
    for row in data.lines() {
        let p: Vec<_> = row.split('\t').collect();
        let base: i64 = p[2].parse()?;
        if (p[1] == "date" && base == 999_999_999) || p[6].starts_with("+999999999-") {
            outside_range += 1;
            continue;
        }
        let actual = reduced_date_case(p[0], p[1], base, p[3].parse()?, p[4].parse()?, p[5]);
        let actual = actual.unwrap_or_else(|e| {
            e.downcast_ref::<GuestException>().map_or_else(
                || format!("{e:#}"),
                |e| {
                    e.class()
                        .rsplit('/')
                        .next()
                        .unwrap()
                        .trim_end_matches(';')
                        .to_string()
                },
            )
        });
        assert_eq!(actual, p[6], "{row}");
        checked += 1;
    }
    assert!(checked > 1000);
    println!("JVM differential cases: {checked}; outside existing chrono date range: {outside_range}");
    Ok(())
}

#[test]
#[ignore = "requires MIHON_REDUCED_APK built from tests/fixture/reduced"]
fn reduced_date_dex_initialization_and_follow_up() -> Result<()> {
    let apk = std::fs::read(std::env::var("MIHON_REDUCED_APK")?)?;
    let cancel = AtomicBool::new(false);
    let mut session = crate::Session::open(&apk, &cancel)?;
    assert_eq!(session.sources()[0]["supportsLatest"], false);
    let req = serde_json::json!({"sourceId":"991","method":"supportLatestManga"});
    assert_eq!(session.request(&req, &cancel)?, false);
    let mut vm = fixture(&session.dex, &cancel);
    vm.heap = session.heap;
    vm.statics = session.statics;
    vm.steps = 50000;
    vm.bytes = 1 << 20;
    let source = &session.sources[0].1;
    assert_eq!(vm.call(source, "getHeaders", &[])?, S("2049-01-02".into()));
    let e = vm.call(source, "getFilterList", &[]).unwrap_err();
    assert!(format!("{e:#}").contains("synthetic follow-up"));
    println!("Synthetic DEX: supportsLatest=false; date=2049-01-02; follow-up exception preserved");
    Ok(())
}

#[test]
fn set_builders_preserve_order_and_freeze_all_aliases() -> Result<()> {
    const K: &str = "Lkotlin/collections/SetsKt;";
    const C: &str = "Ljava/util/Collection;";
    const S: &str = "Ljava/util/Set;";
    const B: &str = kotlin_collections::SET_BUILDER;
    const I: &str = "Ljava/util/Iterator;";
    let mut vm = blank();
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    for capacity in [vec![], vec![N(0)], vec![N(12)]] {
        let set = invoke(&mut vm, K, "createSetBuilder", &capacity)?;
        assert!(vm.dex.derives(&vm.get(&set)?.class, S));
        assert!(vm.dex.derives(&vm.get(&set)?.class, C));
        let a = V::S("a".into());
        let b = V::S("b".into());
        assert_eq!(invoke(&mut vm, C, "add", &[set.clone(), a.clone()])?, N(1));
        assert_eq!(invoke(&mut vm, S, "add", &[set.clone(), a.clone()])?, N(0));
        let values = vm.collection(
            "Ljava/util/ArrayList;",
            vec![b.clone(), a.clone(), N(0), N(0)],
        )?;
        assert_eq!(
            invoke(
                &mut vm,
                "Lkotlin/collections/CollectionsKt;",
                "addAll",
                &[set.clone(), values.clone()]
            )?,
            N(1)
        );
        assert_eq!(
            invoke(&mut vm, B, "addAll", &[set.clone(), values.clone()])?,
            N(0)
        );
        assert_eq!(vm.get(&set)?.items, vec![a.clone(), b.clone(), N(0)]);
        assert_eq!(
            invoke(&mut vm, C, "remove", &[set.clone(), a.clone()])?,
            N(1)
        );
        let iter = invoke(&mut vm, B, "iterator", &[set.clone()])?;
        assert_eq!(invoke(&mut vm, I, "next", &[iter.clone()])?, b.clone());
        assert_eq!(invoke(&mut vm, K, "build", &[set.clone()])?, set);
        for owner in [B, S, C, "Lkotlin/collections/CollectionsKt;"] {
            for (op, args) in [
                ("add", vec![set.clone(), b.clone()]),
                ("addAll", vec![set.clone(), values.clone()]),
                ("remove", vec![set.clone(), a.clone()]),
                ("removeAll", vec![set.clone(), values.clone()]),
                ("retainAll", vec![set.clone(), values.clone()]),
                ("clear", vec![set.clone()]),
            ] {
                let err = invoke(&mut vm, owner, op, &args).unwrap_err();
                assert!(
                    matches!(
                        err.downcast_ref::<GuestException>(),
                        Some(GuestException::Raised(
                            "Ljava/lang/UnsupportedOperationException;",
                            _
                        ))
                    ),
                    "{owner}.{op}: {err:#}"
                );
            }
        }
        assert!(invoke(&mut vm, I, "remove", &[iter]).is_err());
        assert!(invoke(&mut vm, B, "build", &[set.clone()]).is_err());
        assert_eq!(vm.get(&set)?.items, vec![b, N(0)]);
    }
    let negative = invoke(&mut vm, K, "createSetBuilder", &[N(-1)]).unwrap_err();
    assert!(matches!(
        negative.downcast_ref::<GuestException>(),
        Some(GuestException::Raised(
            "Ljava/lang/IllegalArgumentException;",
            _
        ))
    ));
    let empty = invoke(&mut vm, K, "createSetBuilder", &[])?;
    invoke(&mut vm, B, "build", &[empty.clone()])?;
    assert!(invoke(&mut vm, S, "clear", &[empty.clone()]).is_err());
    assert!(invoke(&mut vm, S, "addAll", &[empty.clone(), empty]).is_err());
    let direct = vm.alloc(B)?;
    invoke(&mut vm, B, "<init>", &[direct.clone(), N(4)])?;
    invoke(&mut vm, B, "add", &[direct.clone(), V::S("x".into())])?;
    let keep = vm.collection("Ljava/util/List;", vec![V::S("x".into())])?;
    assert_eq!(
        invoke(&mut vm, S, "retainAll", &[direct.clone(), keep.clone()])?,
        N(0)
    );
    assert_eq!(
        invoke(&mut vm, S, "removeAll", &[direct.clone(), keep])?,
        N(1)
    );
    assert_eq!(invoke(&mut vm, B, "getSize", &[direct])?, N(0));
    let set = invoke(&mut vm, K, "createSetBuilder", &[])?;
    let bits = N(2.5f64.to_bits() as i64);
    let boxed = invoke(
        &mut vm,
        "Lkotlin/coroutines/jvm/internal/Boxing;",
        "boxDouble",
        &[bits.clone(), N(0)],
    )?;
    let same = invoke(
        &mut vm,
        "Ljava/lang/Double;",
        "valueOf",
        &[bits.clone(), N(0)],
    )?;
    assert_eq!(
        invoke(
            &mut vm,
            "Ljava/lang/Number;",
            "doubleValue",
            &[boxed.clone()]
        )?,
        bits
    );
    invoke(&mut vm, S, "add", &[set.clone(), boxed])?;
    assert_eq!(invoke(&mut vm, S, "add", &[set.clone(), same])?, N(0));
    Ok(())
}

#[test]
fn live_dom_identity_and_lifetime() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    const E: &str = "Lorg/jsoup/nodes/Element;";
    const D: &str = "Lorg/jsoup/nodes/Document;";
    let doc = invoke(
        &mut vm,
        "Lorg/jsoup/Jsoup;",
        "parse",
        &[S("<div><p>x</p><p>x<b>y</b></p></div>".into())],
    )?;
    let parent = invoke(&mut vm, D, "selectFirst", &[doc.clone(), S("div".into())])?;
    let direct = invoke(
        &mut vm,
        D,
        "selectFirst",
        &[doc.clone(), S("p:nth-child(2)".into())],
    )?;
    let nested = invoke(
        &mut vm,
        E,
        "selectFirst",
        &[parent.clone(), S("p:nth-child(2)".into())],
    )?;
    let children = invoke(&mut vm, E, "children", &[parent.clone()])?;
    let child = vm.get(&children)?.items[1].clone();
    let a = vm.get(&direct)?.dom.clone().unwrap();
    for other in [&nested, &child] {
        let b = vm.get(other)?.dom.as_ref().unwrap();
        assert!(std::sync::Arc::ptr_eq(&a.document, &b.document));
        assert_eq!(a.id, b.id);
        assert_eq!(
            invoke(&mut vm, E, "text", &[other.clone()])?,
            S("xy".into())
        );
    }
    let back = invoke(&mut vm, E, "parent", &[nested])?;
    assert_eq!(
        vm.get(&back)?.dom.as_ref().unwrap().id,
        vm.get(&parent)?.dom.as_ref().unwrap().id
    );
    let weak = std::sync::Arc::downgrade(&a.document);
    drop(a);
    vm.heap.clear();
    assert!(weak.upgrade().is_none());

    let mut weak = None;
    let kept = vm.scoped(|vm| {
        let doc = invoke(vm, "Lorg/jsoup/Jsoup;", "parse", &[S("<p>kept</p>".into())])?;
        let child = invoke(vm, D, "selectFirst", &[doc, S("p".into())])?;
        weak = Some(std::sync::Arc::downgrade(
            &vm.get(&child)?.dom.as_ref().unwrap().document,
        ));
        Ok(child)
    })?;
    assert_eq!(invoke(&mut vm, E, "text", &[kept])?, S("kept".into()));
    vm.heap.clear();
    assert!(weak.unwrap().upgrade().is_none());
    Ok(())
}

#[test]
fn live_dom_mutations_preserve_aliases_and_clone_independence() -> Result<()> {
    const E: &str = "Lorg/jsoup/nodes/Element;";
    const D: &str = "Lorg/jsoup/nodes/Document;";
    let mut vm = blank();
    vm.bytes = 1 << 22;
    vm.steps = 100000;
    let doc = invoke(
        &mut vm,
        "Lorg/jsoup/Jsoup;",
        "parse",
        &[S(
            "<main><div class='old'><b>x</b></div><div class='old'><b>x</b></div></main>".into(),
        )],
    )?;
    let parent = invoke(&mut vm, D, "selectFirst", &[doc.clone(), S("main".into())])?;
    let first = invoke(&mut vm, D, "selectFirst", &[doc.clone(), S("div".into())])?;
    let second = invoke(&mut vm, E, "nextElementSibling", &[first.clone()])?;
    let nested = invoke(
        &mut vm,
        E,
        "selectFirst",
        &[parent.clone(), S("div:nth-child(2)".into())],
    )?;
    assert_eq!(nested, second);
    assert_eq!(
        invoke(&mut vm, D, "selectFirst", &[doc.clone(), S(".new".into())])?,
        N(0)
    );
    invoke(
        &mut vm,
        E,
        "addClass",
        &[second.clone(), S("new old".into())],
    )?;
    assert_eq!(
        invoke(&mut vm, E, "className", &[nested.clone()])?,
        S("old new".into())
    );
    assert_eq!(
        invoke(&mut vm, D, "selectFirst", &[doc.clone(), S(".new".into())])?,
        second
    );
    assert_eq!(
        invoke(&mut vm, E, "hasClass", &[first.clone(), S("new".into())])?,
        N(0)
    );
    invoke(
        &mut vm,
        E,
        "before",
        &[second.clone(), S("<i>a</i><i>b</i>".into())],
    )?;
    assert_eq!(
        invoke(&mut vm, E, "text", &[parent.clone()])?,
        S("x ab x".into())
    );
    assert_eq!(invoke(&mut vm, E, "parent", &[second.clone()])?, parent);
    assert_eq!(
        invoke(
            &mut vm,
            D,
            "selectFirst",
            &[doc.clone(), S("div:nth-child(4)".into())]
        )?,
        second
    );
    let added = invoke(
        &mut vm,
        E,
        "appendElement",
        &[second.clone(), S("em".into())],
    )?;
    assert_eq!(
        invoke(
            &mut vm,
            D,
            "selectFirst",
            &[doc.clone(), S("#added".into())]
        )?,
        N(0)
    );
    invoke(
        &mut vm,
        E,
        "attr",
        &[added.clone(), S("id".into()), S("added".into())],
    )?;
    assert_eq!(
        invoke(
            &mut vm,
            D,
            "selectFirst",
            &[doc.clone(), S("#added".into())]
        )?,
        added
    );
    assert_eq!(invoke(&mut vm, E, "parent", &[added.clone()])?, second);
    let copy = invoke(&mut vm, E, "clone", &[second.clone()])?;
    assert_eq!(invoke(&mut vm, E, "parent", &[copy.clone()])?, N(0));
    assert_eq!(invoke(&mut vm, E, "ownerDocument", &[copy.clone()])?, N(0));
    let copy_child = invoke(&mut vm, E, "selectFirst", &[copy.clone(), S("em".into())])?;
    assert_ne!(copy_child, added);
    invoke(
        &mut vm,
        E,
        "addClass",
        &[copy_child.clone(), S("copy".into())],
    )?;
    assert_eq!(
        invoke(&mut vm, E, "hasClass", &[added.clone(), S("copy".into())])?,
        N(0)
    );
    invoke(&mut vm, E, "remove", &[second.clone()])?;
    assert_eq!(invoke(&mut vm, E, "parent", &[second.clone()])?, N(0));
    assert_eq!(invoke(&mut vm, E, "parent", &[added])?, second);
    assert_eq!(
        invoke(&mut vm, D, "selectFirst", &[doc.clone(), S(".new".into())])?,
        N(0)
    );
    assert_eq!(invoke(&mut vm, E, "text", &[nested])?, S("x".into()));
    let copy_doc = invoke(&mut vm, D, "clone", &[doc.clone()])?;
    let p = invoke(
        &mut vm,
        D,
        "selectFirst",
        &[copy_doc.clone(), S("div".into())],
    )?;
    invoke(&mut vm, E, "remove", &[p])?;
    assert_ne!(
        invoke(&mut vm, D, "text", &[copy_doc])?,
        invoke(&mut vm, D, "text", &[doc])?
    );
    Ok(())
}

#[test]
fn live_dom_mutations_are_atomic_at_limits_and_during_cancellation() -> Result<()> {
    const E: &str = "Lorg/jsoup/nodes/Element;";
    for (method, args) in [
        ("addClass", vec![S("changed".into())]),
        ("before", vec![S("<i>a</i><i>b</i><i>c</i>".into())]),
        ("appendElement", vec![S("strong".into())]),
        ("remove", vec![]),
        ("clone", vec![]),
        ("text", vec![S("replacement".into())]),
    ] {
        for limit in [0, 1, 2, 8, 32, 128, 512, 2048] {
            for steps in [false, true] {
                let mut vm = blank();
                vm.bytes = 1 << 20;
                vm.steps = 10000;
                let doc = invoke(
                    &mut vm,
                    "Lorg/jsoup/Jsoup;",
                    "parse",
                    &[S("<div><p class='old'>x</p><p>x</p></div>".into())],
                )?;
                let node = invoke(
                    &mut vm,
                    "Lorg/jsoup/nodes/Document;",
                    "selectFirst",
                    &[doc.clone(), S("p".into())],
                )?;
                let dom = vm.get(&node)?.dom.clone().unwrap();
                let before = dom.document.lock().unwrap().html();
                let heap = vm.heap.len();
                if steps {
                    vm.steps = limit;
                } else {
                    vm.bytes = limit;
                }
                let mut call = vec![node.clone()];
                call.extend(args.clone());
                if invoke(&mut vm, E, method, &call).is_err() {
                    assert_eq!(
                        dom.document.lock().unwrap().html(),
                        before,
                        "{method} {limit} steps={steps}"
                    );
                    assert_eq!(vm.heap.len(), heap);
                }
            }
        }
        let mut vm = blank();
        vm.bytes = 1 << 20;
        vm.steps = 10000;
        let doc = invoke(
            &mut vm,
            "Lorg/jsoup/Jsoup;",
            "parse",
            &[S("<p class='old'>x<b>y</b></p>".into())],
        )?;
        let node = invoke(
            &mut vm,
            "Lorg/jsoup/nodes/Document;",
            "selectFirst",
            &[doc, S("p".into())],
        )?;
        let dom = vm.get(&node)?.dom.clone().unwrap();
        let before = dom.document.lock().unwrap().html();
        let mut call = vec![node];
        call.extend(args);
        crate::http::jsoup::live::CANCEL_AFTER.with(|n| {
            n.set(Some(if matches!(method, "before" | "clone") {
                2
            } else {
                1
            }))
        });
        assert!(invoke(&mut vm, E, method, &call)
            .unwrap_err()
            .to_string()
            .contains("cancelled"));
        assert_eq!(dom.document.lock().unwrap().html(), before, "{method}");
    }
    Ok(())
}

#[test]
fn live_dom_moves_nodes_and_keeps_text_references() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 22;
    vm.steps = 100000;
    const E: &str = "Lorg/jsoup/nodes/Element;";
    const D: &str = "Lorg/jsoup/nodes/Document;";
    let doc = invoke(
        &mut vm,
        "Lorg/jsoup/Jsoup;",
        "parse",
        &[S(
            "<table><tbody><tr><td>a</td><td>b</td></tr></tbody></table><p>end</p>".into(),
        )],
    )?;
    let target = invoke(
        &mut vm,
        D,
        "selectFirst",
        &[doc.clone(), S("td:nth-child(2)".into())],
    )?;
    invoke(
        &mut vm,
        E,
        "before",
        &[target.clone(), S("<td>middle</td>".into())],
    )?;
    assert_eq!(
        invoke(
            &mut vm,
            D,
            "selectFirst",
            &[doc.clone(), S("td:nth-child(3)".into())]
        )?,
        target
    );
    let source_doc = invoke(
        &mut vm,
        "Lorg/jsoup/Jsoup;",
        "parse",
        &[S("<section><b>moved</b></section>".into())],
    )?;
    let source = invoke(
        &mut vm,
        D,
        "selectFirst",
        &[source_doc.clone(), S("section".into())],
    )?;
    let child = invoke(&mut vm, E, "selectFirst", &[source.clone(), S("b".into())])?;
    let end = invoke(&mut vm, D, "selectFirst", &[doc.clone(), S("p".into())])?;
    invoke(&mut vm, E, "before", &[end.clone(), source.clone()])?;
    assert_eq!(invoke(&mut vm, E, "ownerDocument", &[child.clone()])?, doc);
    assert_eq!(invoke(&mut vm, E, "parent", &[child.clone()])?, source);
    assert_eq!(
        invoke(
            &mut vm,
            D,
            "selectFirst",
            &[source_doc, S("section".into())]
        )?,
        N(0)
    );
    invoke(
        &mut vm,
        E,
        "text",
        &[source.clone(), S("new <text>".into())],
    )?;
    assert_eq!(invoke(&mut vm, E, "parent", &[child.clone()])?, N(0));
    assert_eq!(invoke(&mut vm, E, "text", &[child])?, S("moved".into()));
    assert_eq!(
        invoke(&mut vm, E, "html", &[source])?,
        S("new &lt;text&gt;".into())
    );
    let text = vm.alloc("Lorg/jsoup/nodes/TextNode;")?;
    invoke(
        &mut vm,
        "Lorg/jsoup/nodes/TextNode;",
        "<init>",
        &[text.clone(), S("inserted".into())],
    )?;
    invoke(&mut vm, E, "before", &[end.clone(), text.clone()])?;
    assert_eq!(
        invoke(
            &mut vm,
            "Lorg/jsoup/nodes/Node;",
            "nextSibling",
            &[text.clone()]
        )?,
        end
    );
    assert_eq!(
        invoke(&mut vm, "Lorg/jsoup/nodes/TextNode;", "text", &[text])?,
        S("inserted".into())
    );
    let made = vm.alloc(E)?;
    invoke(&mut vm, E, "<init>", &[made.clone(), S("div".into())])?;
    invoke(&mut vm, E, "addClass", &[made.clone(), S("new".into())])?;
    let appended = invoke(&mut vm, E, "appendElement", &[made.clone(), S("a".into())])?;
    invoke(&mut vm, E, "text", &[appended, S("link".into())])?;
    assert_eq!(
        invoke(&mut vm, E, "outerHtml", &[made.clone()])?,
        S("<div class=\"new\"><a>link</a></div>".into())
    );
    let shell = invoke(
        &mut vm,
        D,
        "createShell",
        &[S("https://example.test/".into())],
    )?;
    let body = invoke(&mut vm, D, "body", &[shell.clone()])?;
    invoke(&mut vm, E, "appendChild", &[body.clone(), made.clone()])?;
    assert_eq!(invoke(&mut vm, E, "parent", &[made.clone()])?, body);
    assert_eq!(invoke(&mut vm, E, "ownerDocument", &[made.clone()])?, shell);
    assert!(invoke(&mut vm, E, "appendChild", &[made, body]).is_err());
    Ok(())
}

#[test]
fn live_dom_cross_document_move_is_atomic() -> Result<()> {
    for limit in [0, 1, 4, 64, 256, 1024] {
        let mut vm = blank();
        vm.bytes = 1 << 20;
        vm.steps = 10000;
        let mut docs = vec![];
        let mut nodes = vec![];
        for text in ["<div><b>a</b><b>b</b></div>", "<div>target</div>"] {
            let doc = invoke(&mut vm, "Lorg/jsoup/Jsoup;", "parse", &[S(text.into())])?;
            nodes.push(invoke(
                &mut vm,
                "Lorg/jsoup/nodes/Document;",
                "selectFirst",
                &[doc.clone(), S("div".into())],
            )?);
            docs.push(vm.get(&doc)?.dom.clone().unwrap());
        }
        let before: Vec<_> = docs
            .iter()
            .map(|d| d.document.lock().unwrap().html())
            .collect();
        vm.bytes = limit;
        if invoke(
            &mut vm,
            "Lorg/jsoup/nodes/Element;",
            "appendChild",
            &[nodes[1].clone(), nodes[0].clone()],
        )
        .is_err()
        {
            assert_eq!(
                docs.iter()
                    .map(|d| d.document.lock().unwrap().html())
                    .collect::<Vec<_>>(),
                before
            );
            assert!(std::sync::Arc::ptr_eq(
                &vm.get(&nodes[0])?.dom.as_ref().unwrap().document,
                &docs[0].document
            ));
        }
    }
    Ok(())
}

#[test]
fn live_dom_request_forks_keep_initial_documents_independent() -> Result<()> {
    let mut original = blank();
    original.bytes = 1 << 20;
    original.steps = 10000;
    let doc = invoke(
        &mut original,
        "Lorg/jsoup/Jsoup;",
        "parse",
        &[S("<p>initial</p>".into())],
    )?;
    let p = invoke(
        &mut original,
        "Lorg/jsoup/nodes/Document;",
        "selectFirst",
        &[doc.clone(), S("p".into())],
    )?;
    let mut request = blank();
    request.bytes = 1 << 20;
    request.steps = 10000;
    request.heap = original.heap.clone();
    request.isolate_dom()?;
    invoke(
        &mut request,
        "Lorg/jsoup/nodes/Element;",
        "text",
        &[p.clone(), S("request".into())],
    )?;
    assert_eq!(
        invoke(
            &mut original,
            "Lorg/jsoup/nodes/Element;",
            "text",
            &[p.clone()]
        )?,
        S("initial".into())
    );
    assert_eq!(
        invoke(
            &mut request,
            "Lorg/jsoup/nodes/Document;",
            "selectFirst",
            &[doc, S("p".into())]
        )?,
        p
    );
    let weak = std::sync::Arc::downgrade(&request.get(&p)?.dom.as_ref().unwrap().document);
    drop(request);
    assert!(weak.upgrade().is_none());
    Ok(())
}

#[test]
fn live_dom_collection_mutation_is_atomic_and_requery_deduplicates() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    const D: &str = "Lorg/jsoup/nodes/Document;";
    const ES: &str = "Lorg/jsoup/select/Elements;";
    let doc = invoke(
        &mut vm,
        "Lorg/jsoup/Jsoup;",
        "parse",
        &[S("<div><p>a</p><p>b</p></div>".into())],
    )?;
    let ps = invoke(&mut vm, D, "select", &[doc.clone(), S("p".into())])?;
    let dom = vm.get(&doc)?.dom.clone().unwrap();
    let before = dom.document.lock().unwrap().html();
    crate::http::jsoup::live::CANCEL_AFTER.with(|n| n.set(Some(2)));
    assert!(invoke(&mut vm, ES, "addClass", &[ps.clone(), S("new".into())]).is_err());
    vm.cancel.store(false, Ordering::Relaxed);
    assert_eq!(dom.document.lock().unwrap().html(), before);
    invoke(&mut vm, ES, "addClass", &[ps.clone(), S("new".into())])?;
    let all = invoke(&mut vm, D, "select", &[doc.clone(), S("div,p".into())])?;
    let nested = invoke(&mut vm, ES, "select", &[all, S(".new".into())])?;
    assert_eq!(vm.get(&nested)?.items.len(), 2);
    invoke(&mut vm, ES, "remove", &[ps.clone()])?;
    assert_eq!(invoke(&mut vm, ES, "text", &[ps])?, S("a b".into()));
    assert_eq!(invoke(&mut vm, D, "text", &[doc])?, S("".into()));
    Ok(())
}

#[test]
fn request_body_writes_repeatable_text_and_binary_to_existing_sink() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 65536;
    for (class, field, value, expected) in [
        (
            "Lokhttp3/RequestBody;",
            "text",
            S("한".into()),
            "한".as_bytes().to_vec(),
        ),
        (
            "Lokhttp3/RequestBody;",
            "bytes",
            B(Arc::new(vec![0, 255])),
            vec![0, 255],
        ),
        (
            "Lokhttp3/FormBody;",
            "text",
            S("q=a%2Bb".into()),
            b"q=a%2Bb".to_vec(),
        ),
    ] {
        let body = vm.object(class, field, value)?;
        let sink = vm.stream("Lokio/Buffer;", b"prefix".to_vec())?;
        for _ in 0..2 {
            invoke(&mut vm, class, "writeTo", &[body.clone(), sink.clone()])?;
        }
        assert_eq!(
            vm.unread(&sink)?,
            [b"prefix".as_slice(), &expected, &expected].concat()
        );
    }
    Ok(())
}

#[test]
fn json_comments_and_trailing_commas_are_opt_in_and_preserve_strings() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    let json = vm.alloc("Lkotlinx/serialization/json/Json;")?;
    let text = S(r#"{"한":[1,"escaped\\\" ,]",],}"#.into());
    let parse = |vm: &mut Vm, text: V| {
        invoke(
            vm,
            "Lkotlinx/serialization/json/Json;",
            "parseToJsonElement",
            &[json.clone(), text],
        )
    };
    assert!(parse(&mut vm, text.clone()).is_err());
    invoke(
        &mut vm,
        "Lkotlinx/serialization/json/JsonBuilder;",
        "setAllowTrailingComma",
        &[json.clone(), N(1)],
    )?;
    let result = parse(&mut vm, text)?;
    assert_eq!(
        vm.copy_json(&result)?,
        serde_json::json!({"한": [1, "escaped\\\" ,]"]})
    );
    for invalid in ["[,]", "{,}", "[1,,]", "{\"a\":,}", "[1,]junk"] {
        assert!(parse(&mut vm, S(invalid.into())).is_err(), "{invalid}");
    }
    let codec = vm.alloc("Lkotlinx/serialization/internal/ArrayListSerializer;")?;
    let int = vm.alloc("Lkotlinx/serialization/internal/IntSerializer;")?;
    vm.edit(&codec)?.items.push(int);
    let out = invoke(
        &mut vm,
        "Lkotlinx/serialization/json/Json;",
        "decodeFromString",
        &[json.clone(), codec, S("[1, 2,]".into())],
    )?;
    assert_eq!(vm.get(&out)?.items.len(), 2);
    let comments = S("/*한*/[1, // two\n2,/*end*/]".into());
    assert!(parse(&mut vm, comments.clone()).is_err());
    invoke(
        &mut vm,
        "Lkotlinx/serialization/json/JsonBuilder;",
        "setAllowComments",
        &[json.clone(), N(1)],
    )?;
    let out = parse(&mut vm, comments)?;
    assert_eq!(vm.copy_json(&out)?, serde_json::json!([1, 2]));
    let out = parse(&mut vm, S(r#"["https://a/", "/*literal*/"]"#.into()))?;
    assert_eq!(
        vm.copy_json(&out)?,
        serde_json::json!(["https://a/", "/*literal*/"])
    );
    assert!(parse(&mut vm, S("[1]/*unfinished".into())).is_err());
    invoke(
        &mut vm,
        "Lkotlinx/serialization/json/JsonBuilder;",
        "setAllowTrailingComma",
        &[json.clone(), N(0)],
    )?;
    assert!(parse(&mut vm, S("[1,/*end*/]".into())).is_err());
    Ok(())
}

#[test]
fn kotlin_helpers_used_by_catalogue_extensions() -> Result<()> {
    let mut vm = blank();
    let bytes = vm.alloc("[B")?;
    vm.edit(&bytes)?.items = b"hi?>".iter().map(|b| N((*b).into())).collect();
    for (flags, expected) in [(2, "aGk/Pg=="), (11, "aGk_Pg"), (0, "aGk/Pg==\n")] {
        let text = invoke(
            &mut vm,
            "Landroid/util/Base64;",
            "encodeToString",
            &[bytes.clone(), N(flags)],
        )?;
        assert_eq!(text.text()?, expected);
    }
    let reversed = invoke(
        &mut vm,
        "Lkotlin/text/StringsKt;",
        "reversed",
        &[S("abc".into())],
    )?;
    assert_eq!(reversed.text()?, "cba");
    let spread = vm.alloc("Lkotlin/jvm/internal/SpreadBuilder;")?;
    let class = "Lkotlin/jvm/internal/SpreadBuilder;";
    invoke(&mut vm, class, "add", &[spread.clone(), S("a".into())])?;
    invoke(
        &mut vm,
        class,
        "addSpread",
        &[spread.clone(), bytes.clone()],
    )?;
    assert_eq!(invoke(&mut vm, class, "size", &[spread.clone()])?.num()?, 5);
    let array = invoke(&mut vm, class, "toArray", &[spread, bytes.clone()])?;
    assert_eq!(vm.get(&array)?.items.len(), 5);
    let boxed = invoke(&mut vm, "Ljava/lang/Byte;", "valueOf", &[N(-3)])?;
    let list = vm.alloc("Ljava/util/List;")?;
    vm.edit(&list)?.items = vec![boxed];
    let raw = invoke(
        &mut vm,
        "Lkotlin/collections/CollectionsKt;",
        "toByteArray",
        &[list],
    )?;
    assert!(vm.get(&raw)?.items == vec![N(-3)]);
    Ok(())
}

#[test]
fn cache_control_duration_builders_keep_distinct_values() -> Result<()> {
    let mut vm = blank();
    let class = "Lokhttp3/CacheControl$Builder;";
    let builder = vm.alloc(class)?;
    for (method, field, value) in [
        ("maxAge-LRDsOJo", "maxAge", 2000),
        ("maxStale-LRDsOJo", "maxStale", 4000),
    ] {
        assert!(invoke(&mut vm, class, method, &[builder.clone(), N(value), N(0)])? == builder);
        assert_eq!(vm.get(&builder)?.fields[field].num()?, value);
    }
    let cache = invoke(&mut vm, class, "build", &[builder])?;
    assert_eq!(vm.get(&cache)?.fields["maxAge"].num()?, 2000);
    assert_eq!(vm.get(&cache)?.fields["maxStale"].num()?, 4000);
    Ok(())
}

#[test]
fn negated_attribute_regex_and_dispatcher_limits() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 65536;
    vm.steps = 1000;
    let doc = invoke(&mut vm, "Lorg/jsoup/Jsoup;", "parse", &[S(
            "<div class='gallery'><a>A</a><a rel='sponsored'>B</a><a rel='sponsored-extra'>C</a><a rel='other'>D</a></div>".into()
        )])?;
    for (query, count) in [
        (".gallery a:not([rel~=sponsored])", 2),
        (".gallery :not([rel~=sponsored])", 2),
        (".gallery a[rel~=sponsored]", 2),
    ] {
        let selected = invoke(
            &mut vm,
            "Lorg/jsoup/nodes/Document;",
            "select",
            &[doc.clone(), S(query.into())],
        )?;
        assert_eq!(vm.get(&selected)?.items.len(), count);
    }
    let class = "Lokhttp3/Dispatcher;";
    let dispatcher = vm.alloc(class)?;
    for (method, field) in [
        ("setMaxRequests", "maxRequests"),
        ("setMaxRequestsPerHost", "maxRequestsPerHost"),
    ] {
        for value in [-1, 0] {
            assert!(invoke(&mut vm, class, method, &[dispatcher.clone(), N(value)]).is_err());
        }
        invoke(&mut vm, class, method, &[dispatcher.clone(), N(1)])?;
        assert_eq!(vm.get(&dispatcher)?.fields[field].num()?, 1);
    }
    Ok(())
}

#[test]
fn client_initialization_stays_virtual_and_bounded() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 65536;
    let context = vm.alloc("Landroid/content/Context;")?;
    let dir = invoke(
        &mut vm,
        "Landroid/content/Context;",
        "getExternalCacheDir",
        &[context],
    )?;
    let file = vm.alloc("Ljava/io/File;")?;
    for path in ["../private", "/private", ".."] {
        assert!(invoke(
            &mut vm,
            "Ljava/io/File;",
            "<init>",
            &[file.clone(), dir.clone(), S(path.into())]
        )
        .is_err());
    }
    invoke(
        &mut vm,
        "Ljava/io/File;",
        "<init>",
        &[file.clone(), dir, S("http".into())],
    )?;
    assert_eq!(vm.get(&file)?.fields["path"].text()?, "cache/http");
    let cache = vm.alloc("Lokhttp3/Cache;")?;
    assert!(invoke(
        &mut vm,
        "Lokhttp3/Cache;",
        "<init>",
        &[cache.clone(), file.clone(), N(0), N(0)]
    )
    .is_err());
    invoke(
        &mut vm,
        "Lokhttp3/Cache;",
        "<init>",
        &[cache.clone(), file, N(1024), N(0)],
    )?;
    let builder = vm.alloc("Lokhttp3/OkHttpClient$Builder;")?;
    invoke(
        &mut vm,
        "Lokhttp3/OkHttpClient$Builder;",
        "cache",
        &[builder.clone(), cache],
    )?;
    for (method, key) in [
        ("pingInterval-LRDsOJo", "pingInterval"),
        ("readTimeout-LRDsOJo", "readTimeout"),
        ("writeTimeout-LRDsOJo", "writeTimeout"),
        ("connectTimeout-LRDsOJo", "connectTimeout"),
    ] {
        invoke(
            &mut vm,
            "Lokhttp3/OkHttpClient$Builder;",
            method,
            &[builder.clone(), N(2_000_000), N(0)],
        )?;
        assert_eq!(vm.get(&builder)?.fields[key].num()?, 1_000_000);
        assert!(invoke(
            &mut vm,
            "Lokhttp3/OkHttpClient$Builder;",
            method,
            &[builder.clone(), N(-2), N(0)]
        )
        .is_err());
    }
    let map = vm.alloc("Ljava/util/concurrent/ConcurrentHashMap;")?;
    vm.edit(&map)?.items = vec![S("known".into()), N(7)];
    assert_eq!(
        invoke(
            &mut vm,
            "Ljava/util/concurrent/ConcurrentHashMap;",
            "computeIfAbsent",
            &[map, S("known".into()), N(0)]
        )?
        .num()?,
        7
    );
    assert_eq!(
        invoke(&mut vm, "Ljava/lang/Math;", "max", &[N(-2), N(3)])?.num()?,
        3
    );
    Ok(())
}

#[test]
fn builtin_map_and_identity_transform_deserialize() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 65536;
    vm.steps = 1000;
    let companion = vm.alloc("Lkotlin/jvm/internal/StringCompanionObject;")?;
    let builtins = "Lkotlinx/serialization/builtins/BuiltinSerializersKt;";
    let string = invoke(&mut vm, builtins, "serializer", &[companion])?;
    let map = invoke(
        &mut vm,
        builtins,
        "MapSerializer",
        &[string.clone(), string.clone()],
    )?;
    let transform = vm.alloc("Lkotlinx/serialization/json/JsonTransformingSerializer;")?;
    invoke(
        &mut vm,
        "Lkotlinx/serialization/json/JsonTransformingSerializer;",
        "<init>",
        &[transform.clone(), string],
    )?;
    let json = vm.alloc("Lkotlinx/serialization/json/Json;")?;
    let value = invoke(
        &mut vm,
        "Lkotlinx/serialization/json/Json;",
        "decodeFromString",
        &[json.clone(), transform.clone(), S("\"synthetic\"".into())],
    )?;
    assert_eq!(value.text()?, "synthetic");
    let encoded = invoke(
        &mut vm,
        "Lkotlinx/serialization/json/Json;",
        "encodeToString",
        &[json.clone(), transform, value],
    )?;
    assert_eq!(encoded.text()?, "\"synthetic\"");
    let value = invoke(
        &mut vm,
        "Lkotlinx/serialization/json/Json;",
        "decodeFromString",
        &[
            json.clone(),
            map.clone(),
            S("{\"ko\":\"synthetic\"}".into()),
        ],
    )?;
    assert_eq!(vm.get(&value)?.items.len(), 2);
    assert!(invoke(
        &mut vm,
        "Lkotlinx/serialization/json/Json;",
        "decodeFromString",
        &[json, map, S("{\"ko\":1}".into())]
    )
    .is_err());
    Ok(())
}

#[test]
fn utf16_index_preserves_surrogates_and_budgets() -> Result<()> {
    let mut vm = blank();
    let text = "한".repeat(90) + "🚀";
    let value = S(text.clone().into());
    let class = "Ljava/lang/String;";
    vm.steps = text.len() / 8;
    for (i, unit) in text.encode_utf16().enumerate() {
        assert_eq!(
            invoke(&mut vm, class, "charAt", &[value.clone(), N(i as i64)])?.num()?,
            i64::from(unit)
        );
    }
    assert_eq!(
        invoke(&mut vm, class, "length", std::slice::from_ref(&value))?.num()?,
        92
    );
    assert!(invoke(&mut vm, class, "charAt", &[value.clone(), N(92)]).is_err());
    assert!(invoke(&mut vm, class, "charAt", &[value, N(-1)]).is_err());
    assert_eq!(vm.steps, 0);
    assert_eq!(vm.bytes, 1024 - text.len() * 2);
    assert!(invoke(&mut vm, class, "charAt", &[S("a".repeat(256).into()), N(1)]).is_err());
    vm.steps = 64;
    vm.bytes = 4;
    assert!(invoke(&mut vm, class, "charAt", &[S("b".repeat(256).into()), N(2)]).is_err());
    Ok(())
}

#[test]
fn class_descriptor_and_json_decoder_preserve_object_fields() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 16384;
    let parameters = vm.alloc("[Lkotlinx/serialization/descriptors/SerialDescriptor;")?;
    let descriptor = invoke(
        &mut vm,
        "Lkotlinx/serialization/descriptors/SerialDescriptorsKt;",
        "buildClassSerialDescriptor$default",
        &[S("Record".into()), parameters, N(0), N(4), N(0)],
    )?;
    assert_eq!(vm.get(&descriptor)?.fields["serialName"].text()?, "Record");
    let class = "Lkotlinx/serialization/json/JsonDecoder;";
    let decoder = vm.alloc(class)?;
    vm.serial.insert(
        decoder.index()?,
        serde_json::json!({"items":[1,2],"empty":null}),
    );
    let object = invoke(&mut vm, class, "decodeJsonElement", &[decoder])?;
    let map = "Ljava/util/Map;";
    assert!(vm.dex.derives(&vm.get(&object)?.class, map));
    assert_eq!(
        invoke(&mut vm, map, "size", std::slice::from_ref(&object))?.num()?,
        2
    );
    assert_eq!(
        invoke(&mut vm, map, "isEmpty", std::slice::from_ref(&object))?.num()?,
        0
    );
    let items = invoke(&mut vm, map, "get", &[object, S("items".into())])?;
    assert_eq!(vm.copy_json(&items)?, serde_json::json!([1, 2]));
    Ok(())
}

#[test]
fn android_url_prefixes_match_urlutil() -> Result<()> {
    let mut vm = blank();
    assert_eq!(
        invoke(&mut vm, "Landroid/webkit/URLUtil;", "isValidUrl", &[N(0)])?.num()?,
        0
    );
    for (url, valid) in [
        ("HTTPS://example.org/image.png", true),
        ("http://", true),
        ("file:///android_asset/cover", true),
        ("file:///cookieless_proxy/test", false),
        ("about:blank", true),
        ("content:item", true),
        ("data:,abc", false),
        ("//example.org", false),
        ("한국어", false),
        ("", false),
    ] {
        assert_eq!(
            invoke(
                &mut vm,
                "Landroid/webkit/URLUtil;",
                "isValidUrl",
                &[S(url.into())]
            )?
            .num()?,
            valid as i64,
            "{url}"
        );
    }
    Ok(())
}

#[test]
#[ignore = "requires the verified Jellyfin release in MIHON_COMPAT_DIR"]
fn signed_jellyfin_uses_system_dns_without_network() -> Result<()> {
    use sha2::{Digest, Sha256};
    let path = std::path::PathBuf::from(std::env::var("MIHON_COMPAT_DIR")?)
        .join("aniyomi-all.jellyfin-v16.34.apk");
    let apk = std::fs::read(path)?;
    assert_eq!(
        format!("{:x}", Sha256::digest(&apk)),
        "6e72dfd9643f51a1ec56b26dbde1fca320186a5993c156b49b5af1dfc96d4f1b"
    );
    let cancel = AtomicBool::new(false);
    let session = crate::Session::open(&apk, &cancel)?;
    let mut vm = fixture(&session.dex, &cancel);
    vm.heap = session.heap;
    vm.statics = session.statics;
    vm.steps = 50000;
    vm.bytes = 8 << 20;
    let client = vm.alloc("Lokhttp3/OkHttpClient;")?;
    let builder = invoke(&mut vm, "Lokhttp3/OkHttpClient;", "newBuilder", &[client])?;
    let source = &session.sources[0].1;
    let configured = vm.call(source, "d", std::slice::from_ref(&builder))?;
    assert!(configured == builder);
    let custom = vm.alloc("Lokhttp3/Dns;")?;
    assert!(invoke(
        &mut vm,
        "Lokhttp3/OkHttpClient$Builder;",
        "dns",
        &[builder, custom]
    )
    .is_err());
    assert_eq!(vm.calls, 0);
    Ok(())
}
#[test]
fn array_payload_checks_type_width_and_bounds_before_writing() -> Result<()> {
    let mut vm = blank();
    for (ty, width, n) in [
        ("[B", 1, -1),
        ("[S", 2, -1),
        ("[C", 2, 65535),
        ("[I", 4, -1),
        ("[F", 4, -1),
        ("[J", 8, -1),
        ("[D", 8, -1),
        ("[Z", 1, 1),
    ] {
        let a = vm.alloc(ty)?;
        vm.edit(&a)?.items = vec![N(0), N(42)];
        let mut p = vec![0, 3, width, 0, 1, 0, 0, 0];
        p.extend([if ty == "[Z" { 1 } else { 255 }; 8]);
        vm.fill_array(&a, &p)?;
        assert!(vm.get(&a)?.items == [N(n), N(42)]);
        assert!(vm.fill_array(&a, &p[..9]).is_err());
        p[4] = 3;
        assert!(vm.fill_array(&a, &p).is_err());
        p[4] = 1;
        p[2] = 3;
        assert!(vm.fill_array(&a, &p).is_err());
        p[2] = width;
        p[1] = 1;
        assert!(vm.fill_array(&a, &p).is_err());
        assert!(vm.get(&a)?.items == [N(n), N(42)]);
    }
    assert!(run(&[0x26, 0xffff, 0xffff], false).is_err());
    assert!(run(&[0x26, 3, 0, 0x300], false).is_err());
    Ok(())
}
#[test]
fn charset_aliases_match_jvm() -> Result<()> {
    for name in [
        "MS932",
        "windows-31J",
        "ms932",
        "csWindows31J",
        "Windows-932",
    ] {
        assert_eq!(charset_name(name)?, "windows-31j");
    }
    assert_eq!(charset_name("sJis")?, "Shift_JIS");
    assert_eq!(charset_name("UTF8")?, "UTF-8");
    for name in ["", "bad name", "-ms932"] {
        assert_eq!(
            charset_name(name).unwrap_err().to_string(),
            "IllegalCharsetNameException"
        );
    }
    assert_eq!(
        charset_name("x-unknown").unwrap_err().to_string(),
        "UnsupportedCharsetException"
    );
    let mut vm = blank();
    for (name, expected) in [("euc_kr", "%3F"), ("MS949", "%94%EE")] {
        let value = invoke(
            &mut vm,
            "Ljava/net/URLEncoder;",
            "encode",
            &[S("한글 가나다 뷁".into()), S(name.into())],
        )?;
        assert_eq!(
            value.text()?,
            format!("%C7%D1%B1%DB+%B0%A1%B3%AA%B4%D9+{expected}")
        );
    }
    let enc = invoke(
        &mut vm,
        "Ljava/nio/charset/Charset;",
        "forName",
        &[S("Ms932".into())],
    )?;
    let data = invoke(
        &mut vm,
        "Ljava/lang/String;",
        "getBytes",
        &[S("花と星".into()), enc.clone()],
    )?;
    let bytes = vm
        .get(&data)?
        .items
        .iter()
        .map(|n| n.num().map(|x| x as u8))
        .collect::<Result<Vec<_>>>()?;
    assert_eq!(bytes, [0x89, 0xd4, 0x82, 0xc6, 0x90, 0xaf]);
    assert_eq!(
        vm.charset(&enc)?.decode_without_bom_handling(&bytes).0,
        "花と星"
    );
    Ok(())
}
#[test]
fn mixed_nodes_and_ancestor_selection() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 65536;
    let elem = "Lorg/jsoup/nodes/Element;";
    let doc = invoke(
        &mut vm,
        "Lorg/jsoup/Jsoup;",
        "parse",
        &[S("<div><p> a  <i>나</i><br> b </p></div>".into())],
    )?;
    let p = invoke(
        &mut vm,
        "Lorg/jsoup/nodes/Document;",
        "selectFirst",
        &[doc, S("p".into())],
    )?;
    let whole = invoke(&mut vm, elem, "wholeText", std::slice::from_ref(&p))?;
    assert_eq!(whole.text()?, " a  나\n b ");
    let list = invoke(&mut vm, elem, "childNodes", std::slice::from_ref(&p))?;
    let children = vm.get(&list)?.items.clone();
    assert_eq!(children.len(), 4);
    let text = invoke(
        &mut vm,
        "Lorg/jsoup/nodes/TextNode;",
        "getWholeText",
        &children[..1],
    )?;
    assert_eq!(text.text()?, " a  ");
    let parent = invoke(&mut vm, elem, "parent", &children[1..2])?;
    assert!(parent == p);
    const NODE: &str = "Lorg/jsoup/nodes/Node;";
    let next = invoke(&mut vm, elem, "nextSibling", &children[1..2])?;
    assert!(next == children[2]);
    let picked = invoke(&mut vm, elem, "selectFirst", &[p.clone(), S("i".into())])?;
    let next = invoke(&mut vm, elem, "nextSibling", &[picked])?;
    assert_eq!(
        invoke(
            &mut vm,
            "Lorg/jsoup/nodes/Element;",
            "tagName",
            &[next.clone()]
        )?
        .text()?,
        "br"
    );
    let next = invoke(&mut vm, NODE, "nextSibling", &[next])?;
    assert_eq!(
        invoke(
            &mut vm,
            "Lorg/jsoup/nodes/TextNode;",
            "getWholeText",
            &[next.clone()]
        )?
        .text()?,
        " b "
    );
    assert!(invoke(&mut vm, NODE, "nextSibling", &[next])? == N(0));
    let outer = invoke(&mut vm, elem, "parent", &[p])?;
    let matches = invoke(&mut vm, elem, "select", &[outer, S("> p > i".into())])?;
    assert_eq!(vm.get(&matches)?.items.len(), 1);
    Ok(())
}
#[test]
fn java_maps_lists_numbers_and_kotlin_text() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 65536;
    let class = "Ljava/util/HashMap;";
    let map = vm.alloc(class)?;
    invoke(&mut vm, class, "<init>", &[map.clone(), N(8)])?;
    let k = S("ko".into());
    for (v, old) in [(2, 0), (3, 2)] {
        assert_eq!(
            invoke(&mut vm, class, "put", &[map.clone(), k.clone(), N(v)])?.num()?,
            old
        );
    }
    let copy = vm.alloc(class)?;
    invoke(&mut vm, class, "putAll", &[copy.clone(), map])?;
    assert_eq!(invoke(&mut vm, class, "get", &[copy, k])?.num()?, 3);
    let kt = "Lkotlin/text/StringsKt;";
    let lines = invoke(&mut vm, kt, "lines", &[S("가\r\nb\rc\n".into())])?;
    assert_eq!(
        vm.get(&lines)?
            .items
            .iter()
            .map(V::text)
            .collect::<Result<Vec<_>>>()?,
        ["가", "b", "c", ""]
    );
    let cl = "Ljava/util/ArrayList;";
    let items = vm.alloc(cl)?;
    assert_eq!(
        invoke(&mut vm, cl, "addAll", &[items.clone(), lines])?.num()?,
        1
    );
    assert_eq!(vm.get(&items)?.items.len(), 4);
    assert_eq!(
        invoke(
            &mut vm,
            kt,
            "endsWith",
            &[S("xBC".into()), S("bc".into()), N(1)]
        )?
        .num()?,
        1
    );
    for (a, b, c) in [
        (-0., 0., -1),
        (-f32::NAN, f32::NAN, 0),
        (f32::NAN, f32::INFINITY, 1),
    ] {
        assert_eq!(
            invoke(
                &mut vm,
                "Ljava/lang/Float;",
                "compare",
                &[N(a.to_bits().into()), N(b.to_bits().into())]
            )?
            .num()?,
            c
        );
    }
    Ok(())
}
#[test]
fn json_entries_null_and_indexed_values() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 65536;
    let a = vm.json_element(serde_json::Value::Null)?;
    assert!(a == vm.json_element(serde_json::Value::Null)?);
    assert!(vm.dex.derives(
        &vm.get(&a)?.class,
        "Lkotlinx/serialization/json/JsonPrimitive;"
    ));
    let obj = vm.json_element(serde_json::json!({"id":"23"}))?;
    let entries = invoke(
        &mut vm,
        "Lkotlinx/serialization/json/JsonObject;",
        "entrySet",
        &[obj],
    )?;
    let entry = vm.get(&entries)?.items[0].clone();
    let value = invoke(&mut vm, "Ljava/util/Map$Entry;", "getValue", &[entry])?;
    assert_eq!(
        invoke(
            &mut vm,
            "Lkotlinx/serialization/json/JsonElementKt;",
            "getInt",
            &[value]
        )?
        .num()?,
        23
    );
    let invalid = vm.json_element(serde_json::json!(2147483648_i64))?;
    assert!(invoke(
        &mut vm,
        "Lkotlinx/serialization/json/JsonElementKt;",
        "getInt",
        &[invalid]
    )
    .is_err());
    let f = vm.alloc("Ljava/text/SimpleDateFormat;")?;
    vm.set(&f, "pattern", S("yyyy-MM-dd".into()))?;
    let parsed = invoke(
        &mut vm,
        "Ljava/text/SimpleDateFormat;",
        "parse",
        &[f, S("1970-01-02".into()), N(0)],
    )?;
    assert_eq!(
        invoke(&mut vm, "Ljava/util/Date;", "getTime", &[parsed])?.num()?,
        86400000
    );
    Ok(())
}

#[test]
fn json_text_and_peek_are_bounded_and_non_consuming() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 65536;
    let json = "Lkotlinx/serialization/json/Json$Default;";
    let text = S(r#"[null,{"id":42}]"#.into());
    let arr = invoke(&mut vm, json, "parseToJsonElement", &[N(0), text.clone()])?;
    assert!(
        invoke(
            &mut vm,
            "Lkotlinx/serialization/json/JsonArray;",
            "toString",
            &[arr]
        )? == text
    );
    let r = vm.alloc("Lokhttp3/Response;")?;
    let b = vm.alloc("Lokhttp3/ResponseBody;")?;
    vm.set(&b, "string", S("abcd".into()))?;
    vm.set(&r, "body", b.clone())?;
    let peek = invoke(&mut vm, "Lokhttp3/Response;", "peekBody", &[r, N(2), N(0)])?;
    assert_eq!(
        invoke(&mut vm, "Lokhttp3/ResponseBody;", "string", &[peek])?.text()?,
        "ab"
    );
    assert_eq!(
        invoke(&mut vm, "Lokhttp3/ResponseBody;", "string", &[b])?.text()?,
        "abcd"
    );
    Ok(())
}
#[test]
fn kotlin_rounding_and_mutable_text() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 65536;
    for (x, expected) in [(-1.5f32, -1), (1.5, 2), (f32::INFINITY, i32::MAX as i64)] {
        assert_eq!(
            invoke(
                &mut vm,
                "Lkotlin/math/MathKt;",
                "roundToInt",
                &[N(x.to_bits().into())]
            )?
            .num()?,
            expected
        );
    }
    let sb = "Ljava/lang/StringBuilder;";
    let kt = "Lkotlin/text/StringsKt;";
    let b = vm.alloc(sb)?;
    let data = vm.alloc("[Ljava/lang/String;")?;
    vm.edit(&data)?.items = vec![S("한".into()), S("🌊".into())];
    assert_eq!(
        invoke(&mut vm, kt, "isBlank", std::slice::from_ref(&b))?.num()?,
        1
    );
    invoke(&mut vm, kt, "append", &[b.clone(), data])?;
    assert_eq!(
        invoke(&mut vm, kt, "isBlank", std::slice::from_ref(&b))?.num()?,
        0
    );
    assert_eq!(invoke(&mut vm, sb, "length", &[b])?.num()?, 3);
    let buffer = vm.alloc(sb)?;
    let set = vm.alloc("Ljava/util/ArrayList;")?;
    vm.edit(&set)?.items = vec![S("A".into()), S("B".into())];
    let out = invoke(
        &mut vm,
        "Lkotlin/collections/CollectionsKt;",
        "joinTo$default",
        &[
            set,
            buffer.clone(),
            S("/".into()),
            S("[".into()),
            S("]".into()),
            N(1),
            N(0),
            N(0),
            N(96),
            N(0),
        ],
    )?;
    assert!(out == buffer);
    assert_eq!(&*vm.get(&out)?.buffer, "[A/...]");
    Ok(())
}
#[test]
fn query_counts_redirects_and_byte_ranges() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 65536;
    for (query, n) in [("", 0), ("?", 1), ("?a&b=2&a=%26&", 4)] {
        let r = vm.alloc("Lokhttp3/HttpUrl;")?;
        vm.set(&r, "url", S(format!("https://example.org/{query}").into()))?;
        assert_eq!(
            invoke(&mut vm, "Lokhttp3/HttpUrl;", "querySize", &[r])?.num()?,
            n
        );
    }
    for (code, n) in [
        (200, 0),
        (300, 1),
        (302, 1),
        (304, 0),
        (307, 1),
        (308, 1),
        (403, 0),
    ] {
        let r = vm.alloc("Lokhttp3/Response;")?;
        vm.set(&r, "code", N(code))?;
        assert_eq!(
            invoke(&mut vm, "Lokhttp3/Response;", "isRedirect", &[r])?.num()?,
            n
        );
    }
    let bytes = invoke(
        &mut vm,
        "Lokio/ByteString$Companion;",
        "decodeHex",
        &[N(0), S("eab080".into())],
    )?;
    for (off, n) in [(-1, 0), (0, 0), (1, 1), (2, 0)] {
        assert_eq!(
            invoke(
                &mut vm,
                "Lokio/BufferedSource;",
                "rangeEquals",
                &[S("a가".into()), N(off), N(0), bytes.clone()]
            )?
            .num()?,
            n
        );
    }
    let array = vm.json_element(serde_json::json!([1, 2]))?;
    let value = invoke(
        &mut vm,
        "Lkotlinx/serialization/json/JsonArray;",
        "get",
        &[array, N(1)],
    )?;
    assert_eq!(vm.serial.get(&value.index()?), Some(&2.into()));
    let d = vm.alloc("[C")?;
    vm.edit(&d)?.items = vec![N(44), N(58)];
    let result = invoke(
        &mut vm,
        "Lkotlin/text/StringsKt;",
        "split$default",
        &[S("한:둘,셋,".into()), d, N(0), N(0), N(6), N(0)],
    )?;
    assert_eq!(
        vm.get(&result)?
            .items
            .iter()
            .map(V::text)
            .collect::<Result<Vec<_>>>()?,
        ["한", "둘", "셋", ""]
    );
    Ok(())
}
#[test]
fn private_suffix_is_not_a_host_permission() -> Result<()> {
    let mut vm = blank();
    let class = "Lokhttp3/HttpUrl;";
    for (domain, expected) in [
        ("a.b.example.co.uk", Some("example.co.uk")),
        ("a.b.github.io", Some("b.github.io")),
        ("127.0.0.1", None),
        ("co.uk", None),
    ] {
        let r = vm.alloc(class)?;
        vm.set(&r, "url", S(format!("https://{domain}/").into()))?;
        let result = invoke(&mut vm, class, "topPrivateDomain", &[r])?;
        assert_eq!(result.text().ok(), expected);
    }
    Ok(())
}
#[test]
fn segments_split_before_percent_decoding() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 8192;
    let class = "Lokhttp3/HttpUrl;";
    for (input, expected) in [
        ("", vec![""]),
        ("/", vec![""]),
        ("/a//b/", vec!["a", "", "b", ""]),
        ("/%2F/%3f/%23/%252F", vec!["/", "?", "#", "%2F"]),
        ("/a+b/%2B/%20/%ED%95%9C?x=y", vec!["a+b", "+", " ", "한"]),
        ("/%C3%28", vec!["�("]),
    ] {
        let url = vm.alloc(class)?;
        vm.set(&url, "url", S(format!("https://example.org{input}").into()))?;
        let list = invoke(&mut vm, class, "pathSegments", std::slice::from_ref(&url))?;
        assert_eq!(
            vm.get(&list)?
                .items
                .iter()
                .map(V::text)
                .collect::<Result<Vec<_>>>()?,
            expected
        );
        let encoded = invoke(&mut vm, class, "encodedPathSegments", &[url])?;
        assert_eq!(vm.get(&encoded)?.items.len(), expected.len());
    }
    Ok(())
}
#[test]
fn kotlin_char_edges_use_utf16_and_default_case_mask() -> Result<()> {
    let mut vm = blank();
    for (name, text, ch, mask, expected) in [
        ("startsWith$default", "ABC", 97, 0, 1),
        ("startsWith$default", "ABC", 97, 2, 0),
        ("endsWith$default", "테스트", 0xd2b8, 2, 1),
        ("endsWith$default", "a😀", 0xde00, 2, 1),
        ("startsWith$default", "", 0, 0, 0),
    ] {
        let m = Member {
            key: Default::default(),
            class: "Lkotlin/text/StringsKt;".into(),
            name: name.into(),
            shorty: Some("ZLCZIL".into()),
            code: None,
        };
        assert_eq!(
            vm.host(&m, &[S(text.into()), N(ch), N(1), N(mask), N(0)], 0)?
                .num()?,
            expected
        );
    }
    Ok(())
}

#[test]
fn kotlin_delimiters_match_jvm() -> Result<()> {
    let mut vm = blank();
    for (input, expected) in [
        ("", "||대체|대체|"),
        ("없음", "없음|없음|대체|대체|없음"),
        ("한:둘:셋", "둘:셋|둘:셋|둘:셋|대체|한:둘:셋"),
        ("ab::c", ":c|:c|:c|c|ab::c"),
        (":", "|||대체|:"),
    ] {
        let mut actual = vec![];
        for (delimiter, default) in [
            (N(58), true),
            (S(":".into()), true),
            (N(58), false),
            (S("::".into()), false),
            (S("".into()), true),
        ] {
            let mut args = vec![S(input.into()), delimiter, S("대체".into())];
            let direct = invoke(&mut vm, "Lkotlin/text/StringsKt;", "substringAfter", &args)?;
            args.extend([N(if default { 2 } else { 0 }), N(0)]);
            let value = invoke(
                &mut vm,
                "Lkotlin/text/StringsKt;",
                "substringAfter$default",
                &args,
            )?;
            if !default {
                assert!(direct == value);
            }
            actual.push(value.text()?.to_owned());
        }
        assert_eq!(actual.join("|"), expected);
    }
    Ok(())
}
#[test]
fn linked_set_deduplicates_across_collection_views() -> Result<()> {
    let mut vm = blank();
    let class = "Ljava/util/LinkedHashSet;";
    let set = vm.alloc(class)?;
    invoke(&mut vm, class, "<init>", &[set.clone(), N(16)])?;
    for (view, key, added) in [
        (class, "B", 1),
        ("Ljava/util/Collection;", "A", 1),
        ("Ljava/util/Set;", "B", 0),
    ] {
        assert_eq!(
            invoke(&mut vm, view, "add", &[set.clone(), S(key.into())])?.num()?,
            added
        );
    }
    let copy = vm.alloc(class)?;
    invoke(&mut vm, class, "<init>", &[copy.clone(), set.clone()])?;
    assert_eq!(
        invoke(&mut vm, class, "addAll", &[copy.clone(), set])?.num()?,
        0
    );
    invoke(&mut vm, class, "remove", &[copy.clone(), S("B".into())])?;
    invoke(&mut vm, class, "add", &[copy.clone(), S("B".into())])?;
    let iter = invoke(&mut vm, class, "iterator", &[copy])?;
    for key in ["A", "B"] {
        assert_eq!(
            invoke(
                &mut vm,
                "Ljava/util/Iterator;",
                "next",
                std::slice::from_ref(&iter)
            )?
            .text()?,
            key
        );
    }
    Ok(())
}
#[test]
fn resolved_urls_preserve_query_and_escapes_without_granting_network() -> Result<()> {
    let mut vm = blank();
    let class = "Lokhttp3/HttpUrl;";
    let base = vm.alloc(class)?;
    vm.set(&base, "url", S("https://example.org/dir/list?p=1".into()))?;
    assert!(invoke(&mut vm, class, "isHttps", std::slice::from_ref(&base))? == N(1));
    let builder = invoke(&mut vm, class, "newBuilder", std::slice::from_ref(&base))?;
    for field in ["username", "password"] {
        invoke(
            &mut vm,
            "Lokhttp3/HttpUrl$Builder;",
            field,
            &[builder.clone(), S("".into())],
        )?;
        assert!(invoke(
            &mut vm,
            "Lokhttp3/HttpUrl$Builder;",
            field,
            &[builder.clone(), S("blocked".into())]
        )
        .is_err());
    }
    let marked = vm.alloc(class)?;
    vm.set(&marked, "url", S("https://example.org/#a%20b".into()))?;
    let whole = |vm: &mut Vm, r: &V| invoke(vm, class, "encodedFragment", std::slice::from_ref(r));
    assert_eq!(whole(&mut vm, &marked)?, S("a%20b".into()));
    assert_eq!(whole(&mut vm, &base)?, N(0));
    let client = vm.alloc("Lokhttp3/OkHttpClient;")?;
    let jar = invoke(&mut vm, "Lokhttp3/OkHttpClient;", "cookieJar", &[client])?;
    let cookies = invoke(
        &mut vm,
        "Lokhttp3/CookieJar;",
        "loadForRequest",
        &[jar, base.clone()],
    )?;
    assert!(vm.get(&cookies)?.items.is_empty());
    for (link, expected) in [
        (
            "../title%2Fone?q=a%20b",
            "https://example.org/title%2Fone?q=a%20b",
        ),
        ("?titleId=123", "https://example.org/dir/list?titleId=123"),
        ("a b", "https://example.org/dir/a%20b"),
        ("https://other.invalid/", "https://other.invalid/"),
        ("#a", "https://example.org/dir/list?p=1#a"),
    ] {
        let url = invoke(&mut vm, class, "resolve", &[base.clone(), S(link.into())])?;
        assert_eq!(
            invoke(&mut vm, class, "toString", &[url])?.text()?,
            expected
        );
    }
    for link in [
        "https://[",
        "https://bad host/",
        "file:///a",
        "ftp://example.org",
        "https://host:bad",
    ] {
        assert!(invoke(&mut vm, class, "resolve", &[base.clone(), S(link.into())])? == N(0));
    }
    assert_eq!(vm.calls, 0);
    Ok(())
}

#[test]
fn edits_are_staged_typed_and_isolated_by_file() -> Result<()> {
    use crate::store::{EDIT, PREF};
    let mut vm = blank();
    vm.bytes = 1 << 20;
    let context = "Landroid/content/Context;";
    let a = invoke(
        &mut vm,
        context,
        "getSharedPreferences",
        &[N(0), S("one".into()), N(0)],
    )?;
    let b = invoke(
        &mut vm,
        context,
        "getSharedPreferences",
        &[N(0), S("two".into()), N(0)],
    )?;
    let e = invoke(&mut vm, PREF, "edit", std::slice::from_ref(&a))?;
    let key = S("demo".into());
    let has =
        |vm: &mut Vm<'_>, r: &V| invoke(vm, PREF, "contains", &[r.clone(), key.clone()])?.num();
    invoke(
        &mut vm,
        EDIT,
        "putString",
        &[e.clone(), key.clone(), S("alpha".into())],
    )?;
    assert_eq!(has(&mut vm, &a)?, 0);
    assert_eq!(
        invoke(&mut vm, EDIT, "commit", std::slice::from_ref(&e))?.num()?,
        1
    );
    assert_eq!(has(&mut vm, &b)?, 0);
    let wrapper = "Landroid/content/ContextWrapper;";
    let args = [N(0), S("one".into()), N(0)];
    let same = invoke(&mut vm, wrapper, "getSharedPreferences", &args)?;
    assert_eq!(has(&mut vm, &same)?, 1);
    assert!(invoke(
        &mut vm,
        wrapper,
        "getSharedPreferences",
        &[N(0), S("one".into()), N(1)]
    )
    .is_err());
    assert_eq!(
        invoke(&mut vm, PREF, "getString", &[a.clone(), key.clone(), N(0)])?.text()?,
        "alpha"
    );
    assert!(invoke(&mut vm, PREF, "getInt", &[a.clone(), key.clone(), N(0)]).is_err());
    invoke(&mut vm, EDIT, "remove", &[e.clone(), key.clone()])?;
    invoke(&mut vm, EDIT, "apply", std::slice::from_ref(&e))?;
    assert_eq!(has(&mut vm, &a)?, 0);
    for (suffix, v) in [
        ("Int", 3),
        ("Boolean", 1),
        ("Long", i64::MAX),
        ("Float", 42),
    ] {
        invoke(
            &mut vm,
            EDIT,
            &format!("put{suffix}"),
            &[e.clone(), key.clone(), N(v)],
        )?;
        invoke(&mut vm, EDIT, "clear", std::slice::from_ref(&e))?;
        invoke(&mut vm, EDIT, "apply", std::slice::from_ref(&e))?;
        assert_eq!(
            invoke(
                &mut vm,
                PREF,
                &format!("get{suffix}"),
                &[a.clone(), key.clone(), N(0)]
            )?
            .num()?,
            v
        );
    }
    invoke(&mut vm, EDIT, "clear", std::slice::from_ref(&e))?;
    invoke(&mut vm, EDIT, "commit", &[e])?;
    assert_eq!(has(&mut vm, &a)?, 0);
    assert_eq!(has(&mut vm, &b)?, 0);
    Ok(())
}

#[test]
fn headers_and_random_reject_invalid_inputs() -> Result<()> {
    let mut vm = blank();
    let of = Member::host("Lokhttp3/Headers$Companion;", "of");
    let values = vm.alloc("[Ljava/lang/String;")?;
    for items in [
        vec![S("key".into())],
        vec![S("".into()), S("ok".into())],
        vec![S("accept".into()), S("bad\r\nheader".into())],
        vec![S("a b".into()), S("ok".into())],
        vec![S("a\u{7f}".into()), S("ok".into())],
        vec![S("caf\u{e9}".into()), S("ok".into())],
    ] {
        vm.edit(&values)?.items = items;
        assert!(vm.host(&of, &[N(0), values.clone()], 0).is_err());
    }
    // OkHttp takes any visible ASCII in a name.
    vm.edit(&values)?.items = ["app_ver", "1", "X.Y~!", "2"].map(|v| S(v.into())).into();
    let made = vm.host(&of, &[N(0), values.clone()], 0)?;
    assert_eq!(vm.get(&made)?.fields["app_ver"], S("1".into()));
    assert_eq!(vm.get(&made)?.fields["x.y~!"], S("2".into()));
    let random = Member::host("Lkotlin/ranges/RangesKt;", "random");
    let range = vm.alloc("Lkotlin/ranges/CharRange;")?;
    let rng = vm.alloc("Lkotlin/random/Random;")?;
    assert!(vm.host(&random, &[range, rng], 0).is_err());
    Ok(())
}

#[test]
fn a_call_asks_as_often_as_its_package_does_until_a_loop_would_not_end() -> Result<()> {
    struct Web(std::cell::Cell<usize>);
    impl crate::Host for Web {
        fn get(&self, _: &url::Url, _: &crate::Headers, _: &AtomicBool) -> Result<crate::Response> {
            Ok(crate::Response {
                status: 200,
                headers: Default::default(),
                body: vec![b'a'; self.0.get()],
            })
        }
    }
    let web = Web(std::cell::Cell::new(1 << 10));
    let mut vm = blank();
    vm.bytes = 1 << 30;
    vm.host = Some(&web);
    let call = vm.alloc("Lokhttp3/Call;")?;
    let request = vm.alloc("Lokhttp3/Request;")?;
    vm.set(&call, "request", request.clone())?;
    let ask = |vm: &mut Vm<'_>, link: String| {
        vm.set(&request, "url", S(link.into()))?;
        vm.exchange(&call, true)
    };
    // Any call, to any site: the pages of a list, each post it links, each host of a video.
    for post in 1..=256 {
        ask(
            &mut vm,
            format!("https://example{}.org/post/{post}", post % 7),
        )?;
    }
    let hard = ask(&mut vm, "https://example.org/post/257".into()).unwrap_err();
    assert_eq!(hard.to_string(), "HTTP limit");
    assert!(hard.downcast_ref::<GuestException>().is_none());
    // A list or a video list keeps the rows it has: the package sees the request fail.
    vm.partial = true;
    let soft = ask(&mut vm, "https://example.org/post/258".into()).unwrap_err();
    assert!(matches!(
        soft.downcast_ref(),
        Some(GuestException::Raised(
            "Ljava/io/IOException;",
            "HTTP limit"
        ))
    ));
    // Late answers may be as large as early ones; what a call may receive in all still ends it.
    web.0.set(400 << 10);
    (vm.calls, vm.gc.received, vm.partial) = (0, 0, false);
    let stopped = (1..=256).find_map(|post| {
        let over = ask(&mut vm, format!("https://example.org/post/{post}")).err()?;
        Some((post, over.to_string()))
    });
    assert_eq!(stopped, Some((103, "response limit".into())));
    Ok(())
}
#[test]
fn waits_take_time_except_while_probing() -> Result<()> {
    let dex = Program::default();
    let cancel = AtomicBool::new(false);
    let mut vm = fixture(&dex, &cancel);
    vm.bytes = 1 << 10;
    const THREAD: &str = "Ljava/lang/Thread;";
    const CONDITION: &str = "Ljava/util/concurrent/locks/Condition;";
    let start = std::time::Instant::now();
    vm.pace = Some(0);
    invoke(&mut vm, THREAD, "sleep", &[N(60_000), N(0)])?;
    let condition = vm.alloc(CONDITION)?;
    let nanos = [condition, N(5_000_000), N(0)];
    invoke(&mut vm, CONDITION, "awaitNanos", &nanos)?;
    let now = invoke(&mut vm, "Landroid/os/SystemClock;", "elapsedRealtime", &[])?;
    assert_eq!(now.num()?, 60_005);
    assert!(start.elapsed().as_secs() < 5);
    vm.pace = None;
    invoke(&mut vm, THREAD, "sleep", &[N(30), N(0)])?;
    assert!(start.elapsed().as_millis() >= 30);
    assert!(invoke(&mut vm, THREAD, "sleep", &[N(60_000), N(0)]).is_err());
    cancel.store(true, Ordering::Relaxed);
    assert!(invoke(&mut vm, THREAD, "sleep", &[N(1000), N(0)]).is_err());
    Ok(())
}
#[test]
fn the_time_of_day_follows_the_made_up_clock() -> Result<()> {
    let mut vm = blank();
    let day = |vm: &mut Vm| invoke(vm, "Ljava/lang/System;", "currentTimeMillis", &[])?.num();
    // A time kept from a real request is at most now when the made-up clock starts.
    let kept = day(&mut vm)?;
    vm.pace = Some(vm.clock());
    let now = day(&mut vm)?;
    assert!((0..1000).contains(&(now - kept)));
    vm.pause(500_000_000)?;
    assert_eq!(day(&mut vm)? - now, 500);
    Ok(())
}

#[test]
fn a_pool_keeps_what_its_work_gave() -> Result<()> {
    let mut vm = blank();
    let pool = invoke(
        &mut vm,
        "Ljava/util/concurrent/Executors;",
        "newFixedThreadPool",
        &[N(4)],
    )?;
    let service = "Ljava/util/concurrent/ExecutorService;";
    assert_eq!(&*vm.get(&pool)?.class, service);
    let done = vm.object("Ljava/util/concurrent/Future;", "result", S("post".into()))?;
    let got = invoke(&mut vm, "Ljava/util/concurrent/Future;", "get", &[done])?;
    assert_eq!(got.text()?, "post");
    let left = invoke(&mut vm, service, "shutdownNow", &[pool])?;
    assert!(vm.get(&left)?.items.is_empty());
    Ok(())
}

#[test]
fn image_request_asks_for_the_page_image() -> Result<()> {
    let mut vm = blank();
    let source = vm.alloc(HTTP)?;
    let page = vm.alloc("Leu/kanade/tachiyomi/source/model/Page;")?;
    vm.set(&page, "imageUrl", S("https://example.org/1.png".into()))?;
    let asked = vm.http_builtin(HTTP, "imageRequest", &[source, page])?;
    let fields = &vm.get(&asked)?.fields;
    assert_eq!(fields["url"].text()?, "https://example.org/1.png");
    assert!(matches!(fields["headers"], R(_)));
    Ok(())
}
#[test]
fn video_preserves_bounded_track_lists() -> Result<()> {
    let mut vm = blank();
    let video = vm.alloc(VIDEO)?;
    let track = vm.alloc(TRACK)?;
    let init = Member::host(TRACK, "<init>");
    vm.host(
        &init,
        &[
            track.clone(),
            S("https://example.org/sub.vtt".into()),
            S("en".into()),
        ],
        0,
    )?;
    let tracks = vm.alloc("Ljava/util/List;")?;
    vm.edit(&tracks)?.items.push(track.clone());
    for k in ["subtitleTracks", "audioTracks"] {
        vm.set(&video, k, tracks.clone())?;
    }
    let item = vm.model(&video, &mut 1024)?;
    assert_eq!(
        item["subtitleTracks"][0],
        serde_json::json!({"url":"https://example.org/sub.vtt","lang":"en"})
    );
    assert_eq!(item["audioTracks"], item["subtitleTracks"]);
    assert!(vm.model(&video, &mut 1).is_err());
    vm.edit(&tracks)?.items.resize(65, track);
    assert!(vm.model(&video, &mut 100000).is_err());
    Ok(())
}
#[test]
fn a_video_may_leave_its_title_to_the_default() -> Result<()> {
    let mut vm = blank();
    let video = vm.alloc(VIDEO)?;
    let mut args = vec![N(0); 17];
    args[0] = video.clone();
    args[1] = S("https://example.org/v.mp4".into());
    assert!(invoke(&mut vm, VIDEO, "<init>", &args).is_err());
    args[15] = N(0x3ffe);
    invoke(&mut vm, VIDEO, "<init>", &args)?;
    let title = invoke(&mut vm, VIDEO, "getVideoTitle", &[video.clone()])?;
    assert_eq!(title.text()?, "");
    args[2] = S("720p".into());
    args[15] = N(0x3ffd);
    let named = invoke(&mut vm, VIDEO, "copy$default", &args)?;
    assert_ne!(named, video);
    for (method, expected) in [
        ("getVideoTitle", "720p"),
        ("getQuality", "720p"),
        ("getVideoUrl", "https://example.org/v.mp4"),
    ] {
        let text = invoke(&mut vm, VIDEO, method, std::slice::from_ref(&named))?;
        assert_eq!(text.text()?, expected);
    }
    Ok(())
}
#[test]
fn matches_calendars_and_zones_follow_the_platform() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 16;
    vm.steps = 5000;
    let s = |x: &str| S(x.into());
    const RE: &str = "Lkotlin/text/Regex;";
    const MATCH: &str = "Lkotlin/text/MatchResult;";
    let re = vm.alloc(RE)?;
    invoke(&mut vm, RE, "<init>", &[re.clone(), s("([0-9]+)(x)?")])?;
    let found = invoke(
        &mut vm,
        RE,
        "find$default",
        &[re, s("😀가 12"), N(0), N(2), N(0)],
    )?;
    let range = invoke(&mut vm, MATCH, "getRange", &[found.clone()])?;
    const RANGE: &str = "Lkotlin/ranges/IntRange;";
    assert_eq!(
        invoke(&mut vm, RANGE, "getFirst", &[range.clone()])?.num()?,
        4
    );
    assert_eq!(invoke(&mut vm, RANGE, "getLast", &[range])?.num()?, 5);
    let groups = invoke(&mut vm, MATCH, "getGroups", &[found])?;
    const GROUPS: &str = "Lkotlin/text/MatchGroupCollection;";
    let first = invoke(&mut vm, GROUPS, "get", &[groups.clone(), N(1)])?;
    assert_eq!(
        invoke(&mut vm, "Lkotlin/text/MatchGroup;", "getValue", &[first])?.text()?,
        "12"
    );
    assert!(invoke(&mut vm, GROUPS, "get", &[groups, N(2)])? == N(0));

    let list = vm.alloc("Ljava/util/ArrayList;")?;
    vm.edit(&list)?.items = vec![s("a"), s("b")];
    const LIST: &str = "Ljava/util/List;";
    const ITER: &str = "Ljava/util/ListIterator;";
    let it = invoke(&mut vm, LIST, "listIterator", &[list, N(2)])?;
    for want in ["b", "a"] {
        assert_eq!(
            invoke(&mut vm, ITER, "hasPrevious", &[it.clone()])?.num()?,
            1
        );
        assert_eq!(
            invoke(&mut vm, ITER, "previous", &[it.clone()])?.text()?,
            want
        );
    }
    assert_eq!(invoke(&mut vm, ITER, "hasPrevious", &[it])?.num()?, 0);

    // 2024-03-31T10:00:00Z, one month back stays inside February.
    let march = 1_711_879_200_000;
    let february = calendar_add(march, 2, -1)?;
    assert_eq!(
        (calendar_get(february, 2)?, calendar_get(february, 5)?),
        (1, 29)
    );
    assert_eq!(calendar_add(march, 5, -1)?, march - 86_400_000);

    let hour = 3_600_000;
    assert_eq!(zone_shift("Asia/Seoul", march, true), 9 * hour);
    assert_eq!(zone_shift("GMT+05:30", march, true), 5 * hour + hour / 2);
    assert_eq!(zone_shift("GMT-0800", march, false), -8 * hour);
    assert_eq!(zone_shift("nowhere", march, true), 0);
    assert_eq!(zone_shift("America/New_York", march, false), -4 * hour);
    assert_eq!(
        zone_shift("America/New_York", 1_704_153_600_000, false),
        -5 * hour
    );
    assert!(has_offset("yyyy-MM-dd'T'HH:mm:ssZ") && !has_offset("HH:mm:ss 'GMTZ'"));
    const FORMAT: &str = "Ljava/text/SimpleDateFormat;";
    let format = vm.alloc(FORMAT)?;
    invoke(
        &mut vm,
        FORMAT,
        "<init>",
        &[format.clone(), s("yyyy-MM-dd HH:mm")],
    )?;
    let zone = invoke(
        &mut vm,
        "Ljava/util/TimeZone;",
        "getTimeZone",
        &[s("Asia/Seoul")],
    )?;
    invoke(
        &mut vm,
        "Ljava/text/DateFormat;",
        "setTimeZone",
        &[format.clone(), zone],
    )?;
    let date = invoke(
        &mut vm,
        FORMAT,
        "parse",
        &[format.clone(), s("1970-01-01 09:00")],
    )?;
    assert_eq!(vm.get(&date)?.fields["ms"].num()?, 0);
    assert_eq!(
        invoke(&mut vm, FORMAT, "format", &[format, date])?.text()?,
        "1970-01-01 09:00"
    );

    const TEXT: &str = "Lkotlin/text/StringsKt;";
    let windows = invoke(
        &mut vm,
        TEXT,
        "windowed$default",
        &[s("abcde"), N(2), N(2), N(0), N(4), N(0)],
    )?;
    assert!(vm.get(&windows)?.items == [s("ab"), s("cd")]);
    let order = invoke(&mut vm, TEXT, "getCASE_INSENSITIVE_ORDER", &[N(0)])?;
    assert_eq!(vm.host_compare(&order, &s("abc"), &s("ABC"))?, 0);
    assert_eq!(vm.host_compare(&order, &s("a"), &s("B"))?, -1);
    Ok(())
}
#[test]
fn small_text_and_collection_calls_follow_kotlin() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 16;
    vm.steps = 5000;
    let text = |v: V| v.text().map(str::to_owned);
    let s = |x: &str| S(x.into());
    assert_eq!(
        text(invoke(
            &mut vm,
            "Lkotlin/text/StringsKt;",
            "replace",
            &[s("aXbx"), s("x"), s("$1"), N(1)]
        )?)?,
        "a$1b$1"
    );
    assert_eq!(
        text(invoke(
            &mut vm,
            "Lkotlin/text/CharsKt;",
            "titlecase",
            &[N('m' as i64)]
        )?)?,
        "M"
    );
    let re = vm.alloc("Lkotlin/text/Regex;")?;
    invoke(
        &mut vm,
        "Lkotlin/text/Regex;",
        "<init>",
        &[re.clone(), s("[0-9]+")],
    )?;
    assert_eq!(
        text(invoke(
            &mut vm,
            "Lkotlin/text/Regex;",
            "replaceFirst",
            &[re, s("a1b22"), s("-")]
        )?)?,
        "a-b22"
    );
    let list = vm.alloc("Ljava/util/ArrayList;")?;
    vm.edit(&list)?.items = vec![s("b"), s("c"), s("a")];
    const KT: &str = "Lkotlin/collections/CollectionsKt;";
    assert_eq!(
        text(invoke(&mut vm, KT, "maxOrNull", &[list.clone()])?)?,
        "c"
    );
    invoke(&mut vm, KT, "sort", &[list.clone()])?;
    assert!(vm.get(&list)?.items == [s("a"), s("b"), s("c")]);
    let rest = invoke(&mut vm, KT, "minus", &[list.clone(), s("b")])?;
    assert!(vm.get(&rest)?.items == [s("a"), s("c")]);
    let map = vm.alloc("Ljava/util/LinkedHashMap;")?;
    vm.edit(&map)?.items = vec![s("k2"), N(2), s("k1"), N(1)];
    let sorted = invoke(
        &mut vm,
        "Lkotlin/collections/MapsKt;",
        "toSortedMap",
        &[map],
    )?;
    assert!(vm.get(&sorted)?.items == [s("k1"), N(1), s("k2"), N(2)]);
    Ok(())
}
#[test]
fn html_predicates_and_own_text_match_their_subject() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 18;
    vm.steps = 5000;
    let doc=invoke(&mut vm,"Lorg/jsoup/Jsoup;","parse",&[S(r#"<div class="genxed"><a>A</a></div><li>Genre: <a>B</a></li><li>Other <a>C</a></li><iframe src=""></iframe><iframe src="/movie"></iframe><p>가</p><p><i>가</i></p><div><h3>Synopsis</h3><div>Story</div></div><div><h3>Title</h3><div>Other</div></div><ul><li class="key">Author</li><li><a>Writer</a></li></ul><a class="pagination-item">Next</a><a class="pagination-item">Back</a><a class="next">End</a>"#.into())])?;
    let nodes = invoke(
        &mut vm,
        "Lorg/jsoup/nodes/Document;",
        "select",
        &[doc.clone(), S("li".into())],
    )?;
    let first = invoke(
        &mut vm,
        "Lorg/jsoup/select/Elements;",
        "selectFirst",
        &[nodes.clone(), S("a".into())],
    )?;
    assert_eq!(
        invoke(
            &mut vm,
            "Lorg/jsoup/nodes/Element;",
            "text",
            &[first.clone()]
        )?
        .text()?,
        "B"
    );
    assert_eq!(
        invoke(
            &mut vm,
            "Lorg/jsoup/select/Elements;",
            "selectFirst",
            &[nodes, S("img".into())]
        )?
        .num()?,
        0
    );
    for (selector, expected) in [
        ("div.genxed > a, li:contains(Genre:) a", 2),
        ("iframe[src~=.]", 1),
        ("p:containsOwn(가)", 1),
        ("div:has(> h3:contains(Synopsis)) > div", 1),
        ("ul:has(> .key:contains(Author)) a", 1),
        ("ul:has(> a:contains(Writer)) a", 0),
        ("ul:has(a:contains(Writer)) a", 1),
        ("ul li:eq(1)", 1),
        ("ul li:eq(0)", 1),
        ("a:matchesOwn(^Next$)", 1),
        ("li:matchesOwn(^Genre)", 1),
        ("li:matchesOwn(B)", 0),
        (
            "link[rel=next], a.pagination-item:contains(Next), a.next",
            2,
        ),
        ("p:contains(가)", 2),
        ("p:not(p:containsOwn(가))", 1),
    ] {
        let nodes = invoke(
            &mut vm,
            "Lorg/jsoup/nodes/Document;",
            "select",
            &[doc.clone(), S(selector.into())],
        )?;
        assert_eq!(vm.get(&nodes)?.items.len(), expected, "{selector}");
    }
    Ok(())
}

#[test]
fn buffer_consumption_headers_locales_and_nullable_text() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 4096;
    vm.steps = 500;
    let buffer = "Lokio/Buffer;";
    let b = vm.alloc(buffer)?;
    invoke(&mut vm, buffer, "<init>", std::slice::from_ref(&b))?;
    invoke(&mut vm, buffer, "writeUtf8", &[b.clone(), S("가".into())])?;
    let bytes = invoke(
        &mut vm,
        "Lokio/ByteString$Companion;",
        "decodeHex",
        &[N(0), S("21".into())],
    )?;
    invoke(&mut vm, buffer, "write", &[b.clone(), bytes])?;
    assert_eq!(
        invoke(&mut vm, buffer, "getByte", &[b.clone(), N(0), N(0)])?.num()?,
        -22
    );
    assert!(invoke(&mut vm, buffer, "getByte", &[b.clone(), N(4), N(0)]).is_err());
    for expected in ["가!", ""] {
        assert_eq!(
            invoke(&mut vm, buffer, "readUtf8", std::slice::from_ref(&b))?.text()?,
            expected
        );
    }
    let request = "Lokhttp3/Request;";
    let req = vm.alloc(request)?;
    assert_eq!(
        invoke(&mut vm, request, "body", std::slice::from_ref(&req))?.num()?,
        0
    );
    let body = vm.alloc("Lokhttp3/RequestBody;")?;
    vm.set(&req, "post", body.clone())?;
    assert!(invoke(&mut vm, request, "body", &[req])? == body);
    let response = "Lokhttp3/Response;";
    let rb = "Lokhttp3/Response$Builder;";
    let r = vm.alloc(response)?;
    let h = vm.alloc("Lokhttp3/Headers;")?;
    vm.set(&h, "test", S("old".into()))?;
    vm.set(&r, "headers", h.clone())?;
    let builder = invoke(&mut vm, response, "newBuilder", &[r])?;
    invoke(
        &mut vm,
        rb,
        "header",
        &[builder.clone(), S("Test".into()), S("new".into())],
    )?;
    let new = invoke(&mut vm, rb, "build", &[builder])?;
    let updated = invoke(&mut vm, response, "headers", &[new])?;
    assert_eq!(vm.get(&h)?.fields["test"].text()?, "old");
    assert_eq!(vm.get(&updated)?.fields["test"].text()?, "new");
    let it = invoke(&mut vm, "Lokhttp3/Headers;", "iterator", &[updated])?;
    let pair = invoke(
        &mut vm,
        "Ljava/util/Iterator;",
        "next",
        std::slice::from_ref(&it),
    )?;
    assert_eq!(vm.get(&pair)?.fields["getFirst"].text()?, "test");
    assert_eq!(vm.get(&pair)?.fields["getSecond"].text()?, "new");
    assert_eq!(
        invoke(&mut vm, "Ljava/util/Iterator;", "hasNext", &[it])?.num()?,
        0
    );
    let locale = "Ljava/util/Locale$Builder;";
    let l = vm.alloc(locale)?;
    invoke(&mut vm, locale, "<init>", std::slice::from_ref(&l))?;
    invoke(&mut vm, locale, "setLanguage", &[l.clone(), S("KO".into())])?;
    let ko = invoke(&mut vm, locale, "build", std::slice::from_ref(&l))?;
    assert!(invoke(&mut vm, locale, "setLanguage", &[l, S("ko-KR".into())]).is_err());
    assert_eq!(
        invoke(&mut vm, "Ljava/util/Locale;", "getLanguage", &[ko])?.text()?,
        "ko"
    );
    for (a, b, ignore, expected) in [
        (N(0), N(0), 0, 1),
        (N(0), S("".into()), 1, 0),
        (S("Σ".into()), S("ς".into()), 1, 1),
        (S("a".into()), S("A".into()), 0, 0),
        (S("ß".into()), S("SS".into()), 1, 0),
    ] {
        assert_eq!(
            invoke(
                &mut vm,
                "Lkotlin/text/StringsKt;",
                "equals",
                &[a, b, N(ignore)]
            )?
            .num()?,
            expected
        );
    }
    Ok(())
}

#[test]
fn index_and_repeat_use_utf16_and_bound_allocations() -> Result<()> {
    let mut vm = blank();
    let ty = "Lkotlin/text/StringsKt;";
    let args = [S("🎨가가".into()), S("가".into()), N(0), N(0), N(6), N(0)];
    assert_eq!(invoke(&mut vm, ty, "indexOf$default", &args)?.num()?, 2);
    assert_eq!(invoke(&mut vm, ty, "lastIndexOf$default", &args)?.num()?, 3);
    assert_eq!(
        invoke(&mut vm, ty, "repeat", &[S("꽃".into()), N(2)])?.text()?,
        "꽃꽃"
    );
    assert!(invoke(&mut vm, ty, "repeat", &[S("a".into()), N(i64::MAX)]).is_err());
    assert!(invoke(&mut vm, ty, "repeat", &[S("a".into()), N(-1)]).is_err());
    let pad = |vm: &mut Vm, width| invoke(vm, ty, "padStart", &[S("7".into()), N(width), N(48)]);
    assert_eq!(pad(&mut vm, 3)?.text()?, "007");
    assert_eq!(pad(&mut vm, 0)?.text()?, "7");
    assert!(pad(&mut vm, i64::MAX).is_err());
    Ok(())
}

#[test]
fn a_platform_collator_sorts_without_code_in_the_package() -> Result<()> {
    let mut vm = blank();
    let collator = invoke(&mut vm, "Ljava/text/Collator;", "getInstance", &[N(0)])?;
    let list = vm.alloc("Ljava/util/ArrayList;")?;
    for word in ["banana", "Apple", "apple", "가", "cherry"] {
        vm.edit(&list)?.items.push(S(word.into()));
    }
    let ty = "Lkotlin/collections/CollectionsKt;";
    let sorted = invoke(&mut vm, ty, "sortedWith", &[list.clone(), collator])?;
    let words = vm.get(&sorted)?.items.iter().map(V::text);
    assert_eq!(
        words.collect::<Result<Vec<_>>>()?,
        ["apple", "Apple", "banana", "cherry", "가"]
    );
    assert!(invoke(&mut vm, ty, "sortedWith", &[list.clone(), list]).is_err());
    Ok(())
}

#[test]
fn date_patterns_read_like_simple_date_format() -> Result<()> {
    let read = |text: &str, pattern: &str| -> Result<Option<i64>> {
        Ok(parse_date(text, &date_pattern(pattern)?))
    };
    let day = 86_400_000;
    assert_eq!(read("Jan 2, 1970", "MMM d, yyyy")?, Some(day));
    assert_eq!(read("02/01/1970", "dd/MM/yyyy")?, Some(day));
    assert_eq!(
        read("January 02, 1970 trailing", "MMMM dd, yyyy")?,
        Some(day)
    );
    assert_eq!(
        read("1970-01-02 01:30", "yyyy-MM-dd HH:mm")?,
        Some(day + 5_400_000)
    );
    assert_eq!(
        read("1970-01-02T09:00:00+0900", "yyyy-MM-dd'T'HH:mm:ssZ")?,
        Some(day)
    );
    assert_eq!(
        read("1970-01-02T00:00:00.250Z", "yyyy-MM-dd'T'HH:mm:ss.SSSX")?,
        Some(day + 250)
    );
    assert_eq!(read("2 PM", "h a")?, Some(50_400_000));
    assert_eq!(read("Jan 2", "MMM d")?, Some(day));
    assert_eq!(read("2 enero 1970", "d MMMM yyyy")?, None);
    assert_eq!(read("", "yyyy")?, None);
    assert!(date_pattern("yyyy-ww").is_err());
    assert_eq!(
        date_pattern("d 'de' MMMM''yy, 100%")?,
        "%-d de %B'%y, 100%%"
    );
    Ok(())
}

#[test]
fn bytes_print_as_hex_and_integers_in_a_radix() -> Result<()> {
    let mut vm = blank();
    let text = |vm: &mut Vm, n| invoke(vm, "Ljava/lang/Integer;", "toString", &[N(n), N(16)]);
    assert_eq!(text(&mut vm, 255)?.text()?, "ff");
    assert_eq!(text(&mut vm, -26)?.text()?, "-1a");
    assert_eq!(text(&mut vm, 0)?.text()?, "0");
    let boxed = invoke(&mut vm, "Ljava/lang/Byte;", "valueOf", &[N(-3)])?;
    let values = vm.alloc("[Ljava/lang/Object;")?;
    vm.edit(&values)?.items.push(boxed);
    let hex = invoke(
        &mut vm,
        "Ljava/lang/String;",
        "format",
        &[S("%02x".into()), values],
    )?;
    assert_eq!(hex.text()?, "fd");
    Ok(())
}

#[test]
fn numeric_conversions_and_double_arithmetic() -> Result<()> {
    // 7 / 2, truncated toward zero after DEX double division.
    assert_eq!(
        run_registers(
            4,
            &[0x7012, 0x0083, 0x2212, 0x2283, 0x20ce, 0x008a, 0x000f],
            false
        )?,
        3
    );
    assert_eq!(
        run_registers(
            4,
            &[0x9012, 0x0083, 0x2212, 0x2283, 0x00ae, 0x0200, 0x008a, 0x000f],
            false
        )?,
        -3
    );
    Ok(())
}

fn run(words: &[u16], cancel: bool) -> Result<i64> {
    run_registers(1, words, cancel)
}
fn run_registers(registers: u8, words: &[u16], cancel: bool) -> Result<i64> {
    let (dex, m) = guest(registers, words);
    let dexes = Program::default();
    let cancelled = AtomicBool::new(cancel);
    let mut vm = fixture(&dexes, &cancelled);
    vm.execute(&dex, &m, &[], 0)?.num()
}
fn guest(registers: u8, words: &[u16]) -> (Dex, Member) {
    let mut data = vec![0; 16];
    data[0] = registers;
    data[12] = words.len() as u8;
    for word in words {
        data.extend(word.to_le_bytes())
    }
    let dex = Dex {
        data,
        strings: vec![],
        types: vec![],
        fields: vec![],
        public_fields: Default::default(),
        default_statics: Default::default(),
        bridges: Default::default(),
        javascript: Default::default(),
        bodies: Default::default(),
        methods: vec![],
    };
    let m = Member {
        key: Default::default(),
        class: "LTest;".into(),
        name: "count".into(),
        code: Some(0),
        shorty: None,
    };
    (dex, m)
}
#[test]
fn literal_and_branch() {
    assert_eq!(run(&[0xe012, 0x00da, 0xfb00, 0x000f], false).unwrap(), 10);
    assert!(run(&[0x1012, 0x00db, 0, 0x000f], false).is_err());
    assert_eq!(
        run(&[0xe012, 0x00d8, 0x0100, 0x0039, 0xfffe, 0x000f], false).unwrap(),
        0
    );
    assert_eq!(
        run(&[0x0018, 0xffff, 0xffff, 0xffff, 0x7fff, 0x0010], false).unwrap(),
        i64::MAX
    );
}
#[test]
fn bad_indices_truncation_unsupported_op_and_cancel() {
    for words in [
        &[0x010f][..],
        &[0x0018],
        &[0x001a, 0x0001],
        &[0xff28],
        &[0xfe],
        &[0x0028],
    ] {
        assert!(run(words, false).is_err())
    }
    assert!(run(&[0x000f], true).is_err())
}

#[test]
fn xml_tags_and_parser_limits() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 65536;
    vm.steps = 1024;
    let parser = invoke(&mut vm, "Lorg/jsoup/parser/Parser;", "xmlParser", &[])?;
    let xml = r#"<rss xmlns:media="https://example.org/"><item><link>https://example.org/</link><title><![CDATA[테스트 & A]]></title><media:content url="cover.png"/></item></rss>"#;
    let doc = invoke(
        &mut vm,
        "Lorg/jsoup/Jsoup;",
        "parse",
        &[
            S(xml.into()),
            N(0),
            S("https://example.org/".into()),
            parser,
        ],
    )?;
    let item = vm.xml_select(&doc, "item", true)?;
    for (key, prop, expected) in [
        ("link", "text", "https://example.org/"),
        ("title", "text", "테스트 & A"),
        ("media|content", "@url", "cover.png"),
    ] {
        let child = vm.xml_select(&item, key, true)?;
        assert_eq!(vm.get(&child)?.fields[prop].text()?, expected);
    }
    for bad in ["<!DOCTYPE a><a/>", "<item><link></item>", &"<a>".repeat(66)] {
        assert!(vm.xml_document(bad, &N(0)).is_err());
    }
    Ok(())
}
#[test]
fn utf16_and_overlapping_array_writes() -> Result<()> {
    let mut vm = blank();
    let a = vm.alloc("[C")?;
    vm.edit(&a)?.items = vec![N(0); 4];
    invoke(
        &mut vm,
        "Ljava/lang/String;",
        "getChars",
        &[S("a🌏나".into()), N(1), N(4), a.clone(), N(0)],
    )?;
    invoke(
        &mut vm,
        "Ljava/lang/System;",
        "arraycopy",
        &[a.clone(), N(0), a.clone(), N(1), N(3)],
    )?;
    let units: Vec<_> = vm
        .get(&a)?
        .items
        .iter()
        .skip(1)
        .map(|x| x.num().unwrap() as u16)
        .collect();
    assert_eq!(String::from_utf16(&units)?, "🌏나");
    assert!(invoke(
        &mut vm,
        "Ljava/lang/System;",
        "arraycopy",
        &[a.clone(), N(0), a.clone(), N(2), N(3)]
    )
    .is_err());
    let incompatible = vm.alloc("[B")?;
    assert!(invoke(
        &mut vm,
        "Ljava/lang/System;",
        "arraycopy",
        &[a, N(0), incompatible, N(0), N(0)]
    )
    .is_err());
    Ok(())
}
#[test]
fn deferred_completes_once_and_never_invents_a_result() -> Result<()> {
    let mut vm = blank();
    let class = "Lkotlinx/coroutines/CompletableDeferred;";
    let d = invoke(
        &mut vm,
        "Lkotlinx/coroutines/CompletableDeferredKt;",
        "CompletableDeferred$default",
        &[N(0), N(1), N(0)],
    )?;
    assert!(invoke(&mut vm, class, "await", &[d.clone(), N(0)]).is_err());
    assert_eq!(
        invoke(&mut vm, class, "isCompleted", std::slice::from_ref(&d))?.num()?,
        0
    );
    assert_eq!(
        invoke(&mut vm, class, "complete", &[d.clone(), S("ready".into())])?.num()?,
        1
    );
    assert_eq!(
        invoke(&mut vm, class, "complete", &[d.clone(), S("late".into())])?.num()?,
        0
    );
    assert_eq!(
        invoke(&mut vm, class, "await", &[d, N(0)])?.text()?,
        "ready"
    );
    Ok(())
}

#[test]
fn format_collections_and_html_elements_in_order() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 65536;
    vm.steps = 1024;
    let list = vm.alloc("Ljava/util/ArrayList;")?;
    vm.edit(&list)?.items = vec![S("한".into()), N(0), list.clone()];
    assert_eq!(
        invoke(&mut vm, "Ljava/lang/Object;", "toString", &[list])?.text()?,
        "[한, null, (this Collection)]"
    );
    let doc = invoke(
        &mut vm,
        "Lorg/jsoup/Jsoup;",
        "parse",
        &[S("<b>a</b><b>b</b>".into())],
    )?;
    let items = invoke(
        &mut vm,
        "Lorg/jsoup/nodes/Document;",
        "select",
        &[doc, S("b".into())],
    )?;
    assert_eq!(
        invoke(&mut vm, "Ljava/lang/Object;", "toString", &[items])?.text()?,
        "<b>a</b>\n<b>b</b>"
    );
    Ok(())
}

#[test]
fn java_digest_aliases_match_reference_bytes() -> Result<()> {
    let mut vm = blank();
    let class = "Ljava/security/MessageDigest;";
    let bytes = vm.alloc("[B")?;
    vm.edit(&bytes)?.items = vec![N(97), N(98), N(99)];
    for (alg, expected) in [
        (
            "SHA-256",
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        ),
        ("MD5", "900150983cd24fb0d6963f7d28e17f72"),
    ] {
        let h = invoke(&mut vm, class, "getInstance", &[S(alg.into())])?;
        let digest = invoke(&mut vm, class, "digest", &[h, bytes.clone()])?;
        let got: String = vm
            .get(&digest)?
            .items
            .iter()
            .map(|b| format!("{:02x}", b.num().unwrap() as u8))
            .collect();
        assert_eq!(got, expected);
    }
    Ok(())
}

#[test]
fn limits_grow_only_with_what_was_received() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 40 << 20;
    assert_eq!((vm.room(4096), vm.object_room()), (4096, 16384));
    assert_eq!(vm.text_room(), 16384);
    vm.receive(200 << 10)?;
    assert_eq!((vm.room(4096), vm.object_room()), (4096, 81920));
    assert!(vm.steps == 6 << 20 && vm.bytes < 40 << 20);
    assert_eq!(vm.text_room(), 200 << 10);
    let before = vm.bytes;
    vm.receive(200 << 10)?;
    assert_eq!(vm.bytes, before + (600 << 10));
    vm.receive(16 << 20)?;
    assert!(vm.room(4096) > 200_000 && vm.object_room() > 500_000);
    vm.receive(16 << 20)?;
    assert!(vm.receive(16 << 20).is_err());
    Ok(())
}
#[test]
fn large_lists_decode_and_bombs_stop() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 40 << 20;
    vm.steps = 1_000_000;
    let config = vm.alloc("Lkotlinx/serialization/json/Json;")?;
    let text = vm.alloc("Lkotlinx/serialization/internal/StringSerializer;")?;
    let list = vm.alloc("Lkotlinx/serialization/internal/ArrayListSerializer;")?;
    vm.edit(&list)?.items = vec![text];
    let rows = format!("[{}\"end\"] ", "\"a\", ".repeat(100_000));
    let decode = |vm: &mut Vm, rows: &str| {
        let json = "Lkotlinx/serialization/json/Json;";
        let args = [config.clone(), list.clone(), S(rows.into())];
        invoke(vm, json, "decodeFromString", &args)
    };
    let fails = |result: Result<V>, why: &str| {
        let error = result.err().expect("accepted").to_string();
        assert!(error.contains(why), "{error}");
    };
    fails(decode(&mut vm, &rows), "array size");
    vm.receive(16 << 20)?;
    let out = decode(&mut vm, &rows)?;
    assert_eq!(vm.get(&out)?.items.len(), 100_001);
    assert!(vm.get(&out)?.items.last() == Some(&S("end".into())));
    for bad in ["[\"a\"", "[\"a\",]", "[\"a\"] x", "[\"a\" \"b\"]", "["] {
        assert!(decode(&mut vm, bad).is_err(), "{bad}");
    }
    fails(decode(&mut vm, &"[".repeat(1 << 20)), "EOF");
    let deep = format!("{}{}", "[".repeat(5000), "]".repeat(5000));
    fails(decode(&mut vm, &deep), "recursion");
    let bomb = format!("[[{}{{}}]]", "{},".repeat(300_000));
    fails(decode(&mut vm, &bomb), "memory limit");
    Ok(())
}
#[test]
fn endless_guests_stop_after_a_large_answer() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 40 << 20;
    vm.receive(300 << 10)?;
    assert_eq!(vm.steps, 24 * (256 << 10));
    let (unit, method) = guest(1, &[0x0000, 0xff28]);
    let error = vm.execute(&unit, &method, &[], 0).err().context("ran on")?;
    assert!(error.to_string().contains("instruction limit"), "{error}");
    assert!(error.downcast_ref::<GuestException>().is_none());

    // A video list lets the host that ran on fail by itself once, and stops for good at the next.
    (vm.steps, vm.spare_steps) = (1000, 500);
    let error = vm.execute(&unit, &method, &[], 0).err().context("ran on")?;
    assert!(matches!(
        error.downcast_ref(),
        Some(GuestException::Raised(
            "Ljava/io/IOException;",
            "instruction limit"
        ))
    ));
    assert_eq!((vm.steps, vm.spare_steps), (500, 0));
    let error = vm.execute(&unit, &method, &[], 0).err().context("ran on")?;
    assert!(error.downcast_ref::<GuestException>().is_none());
    Ok(())
}
#[test]
fn endless_recursion_stops_on_a_small_stack() -> Result<()> {
    // 512 KiB is what a thread gets on iOS when nobody asks for more. Unoptimized frames are
    // some fifty times larger and get what the app gives its interpreter thread.
    let size = if cfg!(debug_assertions) {
        8 << 20
    } else {
        512 << 10
    };
    let small = std::thread::Builder::new().stack_size(size);
    let run = small.spawn(|| {
        let mut vm = blank();
        vm.steps = 1000;
        let (mut unit, method) = guest(0, &[0x0071, 0, 0, 0x000e]);
        unit.methods = vec![guest(0, &[]).1];
        let error = vm.execute(&unit, &method, &[], 0).err().context("ran on")?;
        assert!(error.to_string().contains("call depth"), "{error}");
        assert_eq!(vm.steps, 1000 - DEPTH);
        Ok(())
    })?;
    run.join().expect("stack overflow")
}
#[test]
fn a_pattern_reads_its_classes_as_java_does() -> Result<()> {
    for (java, read) in [
        (r"\w+\d\s", r"[0-9A-Za-z_]+[0-9][ \t\n\x0B\f\r]"),
        (r"\W\D\S", r"[^0-9A-Za-z_][^0-9][^ \t\n\x0B\f\r]"),
        (r"[\w.-]+[^\d]", r"[0-9A-Za-z_.-]+[^0-9]"),
        (r"[\Wx][a[\s]]", r"[[^0-9A-Za-z_]x][a[ \t\n\x0B\f\r]]"),
        (r"\\w\[\d\]\.", r"\\w\[[0-9]\]\."),
        (r"\Q\w[\E\w", r"\Q\w[\E[0-9A-Za-z_]"),
        (r"\p{InHangul_Syllables}\b\", r"[\uac00-\ud7a3]\b\"),
    ] {
        assert_eq!(java_syntax(java), read, "{java}");
    }
    let mut vm = blank();
    vm.bytes = 8 << 20;
    vm.steps = 1 << 20;
    let mut found = |pattern: &str, text: &str| {
        let regex = vm.object("Lkotlin/text/Regex;", "pattern", S(pattern.into()))?;
        let args = [regex, S(text.into())];
        invoke(&mut vm, "Lkotlin/text/Regex;", "containsMatchIn", &args)
    };
    for (pattern, text, hit) in [
        (r"^\w+$", "abc_09", 1),
        (r"^\w+$", "가나", 0),
        (r"\d", "٣", 0),
        (r"\s", "\u{a0}", 0),
        (r"^[\W]+$", "가 !", 1),
        (r"^[\S]+\s\D$", "가\tx", 1),
        (r"^.\w$", "가a", 1),
    ] {
        assert_eq!(found(pattern, text)?, N(hit), "{pattern} {text}");
    }
    Ok(())
}

#[test]
fn an_address_keeps_its_path_as_written_and_a_list_turns_in_place() -> Result<()> {
    let mut vm = blank();
    for class in ["Ljava/net/URL;", "Ljava/net/URI;"] {
        for (address, path) in [
            ("http://127.0.0.1:3000", ""),
            ("https://a.test?x=/1#/2", ""),
            ("https://a.test/", "/"),
            ("https://a.test/lrr/x?y=1", "/lrr/x"),
        ] {
            let made = vm.alloc(class)?;
            invoke(&mut vm, class, "<init>", &[made.clone(), S(address.into())])?;
            let got = invoke(&mut vm, class, "getPath", &[made.clone()])?;
            assert_eq!(got.text()?, path, "{class} {address}");
            let text = invoke(&mut vm, class, "toString", &[made])?;
            assert_eq!(text.text()?, address);
        }
    }
    let made = vm.alloc("Ljava/net/URL;")?;
    let bad = invoke(&mut vm, "Ljava/net/URL;", "<init>", &[made, S("/x".into())]);
    assert!(bad.is_err_and(|e| e.is::<GuestException>()));
    let uri = "Landroid/net/Uri;";
    let parsed = invoke(&mut vm, uri, "parse", &[S("https://a.test/x".into())])?;
    let builder = invoke(&mut vm, uri, "buildUpon", &[parsed])?;
    let built = invoke(&mut vm, "Landroid/net/Uri$Builder;", "build", &[builder])?;
    assert_eq!(invoke(&mut vm, uri, "getHost", &[built])?.text()?, "a.test");
    let list = vm.alloc("Ljava/util/ArrayList;")?;
    vm.edit(&list)?.items = vec![N(1), N(2), N(3)];
    invoke(
        &mut vm,
        "Lkotlin/collections/CollectionsKt;",
        "reverse",
        &[list.clone()],
    )?;
    assert_eq!(vm.get(&list)?.items, [N(3), N(2), N(1)]);
    Ok(())
}

#[test]
fn large_and_hostile_patterns_stop() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 8 << 20;
    vm.steps = 1 << 20;
    let text = S(("a".repeat(100_000) + "!").into());
    let started = std::time::Instant::now();
    let kotlin = |vm: &mut Vm, pattern: &str, text: &V| {
        let regex = vm.object("Lkotlin/text/Regex;", "pattern", S(pattern.into()))?;
        let args = [regex, text.clone()];
        invoke(vm, "Lkotlin/text/Regex;", "containsMatchIn", &args)
    };
    let java = |vm: &mut Vm, pattern: &str| {
        invoke(
            vm,
            "Ljava/util/regex/Pattern;",
            "compile",
            &[S(pattern.into())],
        )
    };
    for usual in [
        r"(http|ftp|https)://([\w_-]+(?:\.[\w_-]+)+)([\w.,@?^=%&:/~+#-]*[\w@?^=%&/~+#-])",
        r"for\(var f=\[(\d{1,3}(?:,\d{1,3}){15})]",
    ] {
        assert_eq!(kotlin(&mut vm, usual, &text)?, N(0));
        java(&mut vm, usual)?;
    }
    for counted in [
        r"\w{1,1000}",
        r"(\w{1,20}){1,20}",
        r"[\w\s]{1,100}",
        r"(?:/reader\?id=)?(TANK_[0-9]{10}|\w{40})(?:/thumbnail)?",
    ] {
        assert_eq!(kotlin(&mut vm, counted, &text)?, N(1), "{counted}");
        java(&mut vm, counted)?;
    }
    for large in [
        r"\p{L}{1,1000}",
        r"(\p{L}{1,20}){1,20}",
        r"[\p{L}\p{N}]{1,100}",
    ] {
        assert!(kotlin(&mut vm, large, &text).is_err(), "{large}");
        assert!(java(&mut vm, large).is_err(), "{large}");
    }
    for slow_elsewhere in ["(a*)*b", "(a|aa)+$", "(a+)+b"] {
        assert_eq!(kotlin(&mut vm, slow_elsewhere, &text)?, N(0));
    }
    assert!(started.elapsed() < std::time::Duration::from_secs(5));
    let page = "<a href=\"x\">lorem 'ipsum' dolor</a>\n".repeat(30_000);
    let page = S(page.into());
    assert_eq!(kotlin(&mut vm, "(?<=href=)q", &page)?, N(0));
    assert_eq!(kotlin(&mut vm, "(?<=href=)\"x", &page)?, N(1));
    let regex = vm.object("Lkotlin/text/Regex;", "pattern", S(r"(?<=')(\w+)'".into()))?;
    let swapped = invoke(
        &mut vm,
        "Lkotlin/text/Regex;",
        "replaceFirst",
        &[regex, page.clone(), S("<$1>".into())],
    )?;
    assert!(swapped
        .text()?
        .starts_with("<a href=\"x\">lorem '<ipsum> dolor"));
    // Each of these would run for seconds to minutes, and gets a tenth of a second here.
    let started = std::time::Instant::now();
    for endless in [
        r"(?=(a+))\1+b",
        r"(a+)+\1b",
        r"(?:(?=a*b)a)*c",
        r"^(a|a?)+\1$",
    ] {
        vm.gc.matching = std::time::Duration::from_millis(900);
        let error = kotlin(&mut vm, endless, &text).err().context(endless)?;
        assert_eq!(error.to_string(), "pattern time limit", "{endless}");
    }
    assert!(started.elapsed() < std::time::Duration::from_secs(2));
    vm.gc.matching = Default::default();
    let kept = vm.patterns.len();
    assert_eq!(kotlin(&mut vm, r"(a+)+\1b", &S("aab".into()))?, N(1));
    assert_eq!(vm.patterns.len(), kept);
    for n in 0..20 {
        kotlin(&mut vm, &format!("a{n}"), &S("a".into()))?;
    }
    assert_eq!(vm.patterns.len(), 16);
    Ok(())
}
#[test]
fn ranges_arrays_maps_and_builders_grow_with_what_was_received() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 40 << 20;
    vm.steps = 1 << 20;
    let ranges = "Lkotlin/ranges/RangesKt;";
    let range = invoke(&mut vm, ranges, "until", &[N(0), N(1180)])?;
    assert_eq!(vm.get(&range)?.items.len(), 1180);
    assert_eq!(vm.steps, (1 << 20) - 1180 / 64);
    assert!(invoke(&mut vm, ranges, "until", &[N(0), N(4097)]).is_err());
    let pairs = (0..391)
        .map(|n| {
            let pair = vm.object("Lkotlin/Pair;", "getFirst", N(n))?;
            vm.set(&pair, "getSecond", N(n))?;
            Ok(pair)
        })
        .collect::<Result<Vec<_>>>()?;
    let pairs = vm.collection("Ljava/util/List;", pairs)?;
    let before = vm.steps;
    let map = invoke(&mut vm, "Lkotlin/collections/MapsKt;", "mapOf", &[pairs])?;
    assert_eq!(vm.get(&map)?.items.len(), 782);
    assert_eq!(before - vm.steps, 391 * 391 / 64);
    for (class, length, fits) in [
        ("[Ljava/lang/String;", 1869, true),
        ("[Ljava/lang/String;", 4097, false),
        ("[I", 4097, true),
        ("[I", 16385, false),
    ] {
        let (mut unit, method) = guest(1, &[0x0013, length, 0x0023, 0, 0x0021, 0x000f]);
        unit.types = vec![class.into()];
        let made = vm.execute(&unit, &method, &[], 0);
        assert_eq!(made.ok(), fits.then_some(N(length as i64)));
    }
    let builder = "Ljava/lang/StringBuilder;";
    let long = S("가".repeat(10_000).into());
    let text = vm.alloc(builder)?;
    assert!(invoke(&mut vm, builder, "append", &[text.clone(), long.clone()]).is_err());
    vm.receive(40_000)?;
    invoke(&mut vm, builder, "append", &[text.clone(), long.clone()])?;
    assert!(invoke(&mut vm, builder, "append", &[text, long]).is_err());
    Ok(())
}
#[test]
fn finished_calls_leave_only_what_is_reachable() -> Result<()> {
    let mut vm = blank();
    let old = vm.alloc("LOld;")?;
    let make = |vm: &mut Vm| {
        vm.alloc("LGarbage;")?;
        let (inner, outer) = (vm.alloc("LInner;")?, vm.alloc("LOuter;")?);
        vm.serial.insert(inner.index()?, serde_json::json!("가"));
        vm.set(&inner, "back", outer.clone())?;
        vm.edit(&outer)?.items.push(inner);
        Ok(outer)
    };
    let outer = vm.scoped(make)?;
    assert_eq!(vm.heap.len(), 3);
    let inner = vm.get(&outer)?.items[0].clone();
    assert_eq!(&*vm.get(&inner)?.class, "LInner;");
    assert!(vm.get(&inner)?.fields["back"] == outer);
    assert_eq!(vm.serial.get(&inner.index()?), Some(&"가".into()));
    // Something older, or a map outside the heap, may refer to any of it.
    vm.scoped(|vm| {
        let made = make(vm)?;
        vm.set(&old, "kept", made)?;
        Ok(N(0))
    })?;
    assert_eq!(vm.heap.len(), 6);
    vm.scoped(|vm| {
        vm.scoped(|vm| {
            vm.pin();
            make(vm)
        })?;
        Ok(N(0))
    })?;
    assert_eq!(vm.heap.len(), 9);
    vm.scoped(|vm| make(vm).map(|_| N(0)))?;
    assert_eq!(vm.heap.len(), 9);
    Ok(())
}
#[test]
fn answers_are_reused_as_long_as_both_sides_allow() -> Result<()> {
    struct NoHost;
    impl crate::Host for NoHost {
        fn get(&self, _: &url::Url, _: &crate::Headers, _: &AtomicBool) -> Result<crate::Response> {
            bail!("offline")
        }
    }
    let dex = Program::default();
    let cancel = AtomicBool::new(false);
    let store = Default::default();
    let mut vm = fixture(&dex, &cancel);
    vm.host = Some(&NoHost);
    vm.responses = Some(&store);
    vm.bytes = 1 << 20;
    let mut asks = |path: &str, asked: (&str, i64), headers: &[(&str, &str)]| {
        let request = vm.alloc("Lokhttp3/Request;")?;
        vm.set(&request, "url", S(format!("https://a.test/{path}").into()))?;
        let control = vm.alloc("Lokhttp3/CacheControl;")?;
        vm.set(&control, asked.0, N(asked.1))?;
        vm.set(&request, "cacheControl", control)?;
        let mut asks = 0;
        for _ in 0..2 {
            let response = vm.through_cache(1 << 20, &request, |vm| {
                asks += 1;
                let kept = vm.alloc("Lokhttp3/Headers;")?;
                for (name, value) in headers {
                    vm.set(&kept, name, S((*value).into()))?;
                }
                vm.response(200, request.clone(), kept, "본문".into())
            })?;
            let body = vm.get(&response)?.fields["body"].clone();
            assert_eq!(&*vm.body_text(&body, 0)?, "본문");
        }
        Ok::<_, anyhow::Error>(asks)
    };
    let fresh = ("cache-control", "public, max-age=300");
    assert_eq!(asks("fresh", ("maxAgeSeconds", 600), &[fresh])?, 1);
    assert_eq!(
        asks("aged", ("maxAgeSeconds", 600), &[fresh, ("age", "300")])?,
        2
    );
    assert_eq!(asks("strict", ("maxAgeSeconds", 0), &[fresh])?, 2);
    assert_eq!(asks("private", ("noStore", 1), &[fresh])?, 2);
    assert_eq!(asks("network", ("noCache", 1), &[fresh])?, 2);
    assert_eq!(asks("silent", ("maxAgeSeconds", 600), &[])?, 2);
    assert_eq!(
        asks("varies", ("maxAgeSeconds", 600), &[fresh, ("vary", "*")])?,
        2
    );
    let aged = [fresh, ("age", "400")];
    assert_eq!(asks("stale", ("maxStaleSeconds", 3600), &aged)?, 1);
    Ok(())
}

#[test]
fn a_live_document_is_parsed_once_and_queries_charge_traversal() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    const D: &str = "Lorg/jsoup/nodes/Document;";
    let doc = invoke(
        &mut vm,
        "Lorg/jsoup/Jsoup;",
        "parse",
        &[S("<div><p>one</p></div>".into())],
    )?;
    let one = invoke(&mut vm, D, "selectFirst", &[doc.clone(), S("p".into())])?;
    let bytes = vm.bytes;
    let two = invoke(&mut vm, D, "selectFirst", &[doc.clone(), S("p".into())])?;
    assert_eq!(one, two);
    assert_eq!(bytes - std::mem::size_of::<ego_tree::NodeId>(), vm.bytes);
    vm.steps = 0;
    assert!(invoke(&mut vm, D, "selectFirst", &[doc, S("p".into())]).is_err());
    Ok(())
}

#[test]
fn durations_take_every_time_unit_of_the_shared_table() -> Result<()> {
    let mut vm = blank();
    vm.steps = 1000;
    let mut made = |name: &str, n: i64| {
        let unit = vm.object("Lkotlin/time/DurationUnit;", "name", S(name.into()))?;
        invoke(
            &mut vm,
            "Lkotlin/time/DurationKt;",
            "toDuration",
            &[N(n), unit],
        )
    };
    assert!(made("NANOSECONDS", 5)? == N(10));
    assert!(made("MICROSECONDS", 5)? == N(10_000));
    assert!(made("SECONDS", 1)? == N(2_000_000_000));
    let refused = made("WEEKS", 1).err().context("unit")?;
    assert_eq!(refused.to_string(), "unsupported duration unit");
    Ok(())
}

#[test]
fn a_package_catches_what_it_throws_by_the_platform_hierarchy() -> Result<()> {
    // new-instance v0; throw v0; move-exception v0; const/4 v0, 7; return v0
    let (mut dex, mut m) = guest(1, &[0x0022, 0, 0x0027, 0x000d, 0x7012, 0x000f]);
    dex.data[6] = 1;
    // One try over the throw, whose only clause catches type 1 at address 3.
    dex.data.extend([0, 0, 0, 0, 3, 0, 1, 0, 1, 1, 1, 3]);
    m.code = Some(0);
    let state = "Ljava/lang/IllegalStateException;";
    for (thrown, caught, stops) in [
        (state, "Ljava/lang/RuntimeException;", true),
        (state, "Ljava/lang/Throwable;", true),
        (state, "Ljava/io/IOException;", false),
        ("Ljava/net/SocketException;", "Ljava/io/IOException;", true),
        (
            "Ljava/lang/OutOfMemoryError;",
            "Ljava/lang/Exception;",
            false,
        ),
    ] {
        dex.types = vec![thrown.into(), caught.into()];
        let mut vm = blank();
        let result = vm.execute(&dex, &m, &[], 0);
        if stops {
            assert_eq!(result?.num()?, 7, "{thrown} {caught}");
        } else {
            assert_eq!(result.unwrap_err().to_string(), "exception: ");
        }
    }
    Ok(())
}

#[test]
fn text_that_is_not_json_is_a_serialization_failure() -> Result<()> {
    let error = Vm::parse_json("1:\"/static/a.js\"")
        .map(|_| ())
        .unwrap_err();
    let thrown = error.downcast_ref::<GuestException>().context("thrown")?;
    let mut vm = blank();
    for (caught, stops) in [
        ("Lkotlinx/serialization/SerializationException;", true),
        ("Ljava/lang/IllegalArgumentException;", true),
        ("Ljava/io/IOException;", false),
    ] {
        assert_eq!(vm.dex.derives(thrown.class(), caught), stops, "{caught}");
    }
    let uri = invoke(
        &mut vm,
        "Landroid/net/Uri;",
        "parse",
        &[S("https://a.test/x".into())],
    )?;
    let host = invoke(&mut vm, "Landroid/net/Uri;", "getHost", &[uri])?;
    assert_eq!(host.text()?, "a.test");
    Ok(())
}

#[test]
fn exceptions_keep_their_message_and_cause() -> Result<()> {
    let mut vm = blank();
    let io = "Ljava/io/IOException;";
    let cause = vm.alloc(io)?;
    invoke(
        &mut vm,
        io,
        "<init>",
        &[cause.clone(), S("no route".into())],
    )?;
    let outer = vm.alloc("Ljava/lang/RuntimeException;")?;
    let class = "Ljava/lang/RuntimeException;";
    invoke(
        &mut vm,
        class,
        "<init>",
        &[outer.clone(), S("load".into()), cause.clone()],
    )?;
    let base = "Ljava/lang/Throwable;";
    let text = invoke(&mut vm, base, "getMessage", std::slice::from_ref(&outer))?;
    assert_eq!(text.text()?, "load");
    // A package built without shrinking asks under the class it caught.
    let text = invoke(&mut vm, io, "getMessage", std::slice::from_ref(&cause))?;
    assert_eq!(text.text()?, "no route");
    let found = invoke(&mut vm, class, "getCause", std::slice::from_ref(&outer))?;
    assert_eq!(found, cause);
    assert_eq!(invoke(&mut vm, base, "getCause", &[outer])?, cause);
    let missing = invoke(&mut vm, "Ljava/lang/Object;", "getClass", &[N(0)]).unwrap_err();
    assert!(missing.downcast_ref::<GuestException>().is_some());
    Ok(())
}

#[test]
fn boxed_values_are_equal_by_value() -> Result<()> {
    let mut vm = blank();
    let mut boxed = |class: &str, n| vm.object(class, "value", N(n));
    let (a, b, c) = (
        boxed("Ljava/lang/Boolean;", 1)?,
        boxed("Ljava/lang/Boolean;", 1)?,
        boxed("Ljava/lang/Integer;", 1)?,
    );
    let ty = "Lkotlin/jvm/internal/Intrinsics;";
    assert_eq!(invoke(&mut vm, ty, "areEqual", &[a.clone(), b])?, N(1));
    assert_eq!(invoke(&mut vm, ty, "areEqual", &[a.clone(), c])?, N(0));
    assert_eq!(invoke(&mut vm, ty, "areEqual", &[a, N(0)])?, N(0));
    Ok(())
}

#[test]
fn elements_give_raw_data_full_addresses_and_neighbours() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 262144;
    vm.steps = 4096;
    let html = "<p class=a data-link='/one'>1</p><p class=b>2<br>3</p><script>a\n b</script>";
    let args = [S(html.into()), S("https://site.test/x/".into())];
    let doc = invoke(&mut vm, "Lorg/jsoup/Jsoup;", "parse", &args)?;
    let element = "Lorg/jsoup/nodes/Element;";
    let page = "Lorg/jsoup/nodes/Document;";
    let pick =
        |vm: &mut Vm, query: &str| invoke(vm, page, "selectFirst", &[doc.clone(), S(query.into())]);
    let script = pick(&mut vm, "script")?;
    let (first, second) = (pick(&mut vm, ".a")?, pick(&mut vm, ".b")?);
    assert_eq!(
        invoke(&mut vm, element, "data", &[script])?.text()?,
        "a\n b"
    );
    for (method, key) in [("absUrl", "data-link"), ("attr", "abs:data-link")] {
        let url = invoke(&mut vm, element, method, &[first.clone(), S(key.into())])?;
        assert_eq!(url.text()?, "https://site.test/one");
    }
    let next = invoke(&mut vm, element, "nextElementSibling", &[first.clone()])?;
    assert_eq!(
        invoke(
            &mut vm,
            "Lorg/jsoup/nodes/Element;",
            "className",
            &[next.clone()]
        )?
        .text()?,
        "b"
    );
    let back = invoke(&mut vm, element, "previousElementSibling", &[second])?;
    assert_eq!(
        invoke(
            &mut vm,
            "Lorg/jsoup/nodes/Element;",
            "className",
            &[back.clone()]
        )?
        .text()?,
        "a"
    );
    let none = invoke(&mut vm, element, "previousElementSibling", &[first])?;
    assert_eq!(none, N(0));
    let all = invoke(&mut vm, page, "select", &[doc.clone(), S("p".into())])?;
    let left = invoke(
        &mut vm,
        "Lorg/jsoup/select/Elements;",
        "not",
        &[all, S(".a".into())],
    )?;
    assert_eq!(vm.get(&left)?.items.len(), 1);
    let all = invoke(&mut vm, page, "select", &[doc.clone(), S("p".into())])?;
    let list = "Lorg/jsoup/select/Elements;";
    let outer = invoke(&mut vm, list, "outerHtml", std::slice::from_ref(&all))?;
    let each = r#"<p class="a" data-link="/one">1</p>
<p class="b">2<br>3</p>"#;
    assert_eq!(outer.text()?, each);
    for (at, found) in [(1, 1), (2, 0), (-1, 0)] {
        let one = invoke(&mut vm, list, "eq", &[all.clone(), N(at)])?;
        assert_eq!(vm.get(&one)?.items.len(), found);
    }
    for (query, any) in [(".b", 1), (".c", 0)] {
        let is = invoke(&mut vm, list, "is", &[all.clone(), S(query.into())])?;
        assert_eq!(is.num()?, any);
    }
    let whole = invoke(&mut vm, page, "wholeText", &[doc.clone()])?;
    assert_eq!(whole.text()?, "12\n3");
    Ok(())
}

#[test]
fn text_leaves_out_what_scripts_and_styles_hold() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 262144;
    vm.steps = 4096;
    let html = "<div id=x>1<p class=a>2</p><script>var a = 1;</script><style>p{}</style><p>it's (z)<script>f(k) \\d</script></p></div>";
    let args = [S(html.into()), S("https://site.test/".into())];
    let page = "Lorg/jsoup/nodes/Document;";
    let element = "Lorg/jsoup/nodes/Element;";
    let doc = invoke(&mut vm, "Lorg/jsoup/Jsoup;", "parse", &args)?;
    let pick =
        |vm: &mut Vm, query: &str| invoke(vm, page, "select", &[doc.clone(), S(query.into())]);
    let found = pick(&mut vm, "#x")?;
    let block = vm.get(&found)?.items[0].clone();
    assert_eq!(
        invoke(&mut vm, element, "text", &[block.clone()])?.text()?,
        "1 2 it's (z)"
    );
    assert_eq!(invoke(&mut vm, element, "ownText", &[block])?.text()?, "1");
    let found = pick(&mut vm, "script")?;
    let script = vm.get(&found)?.items[0].clone();
    assert_eq!(
        invoke(&mut vm, element, "text", &[script.clone()])?.text()?,
        ""
    );
    assert_eq!(
        invoke(&mut vm, element, "ownText", &[script.clone()])?.text()?,
        ""
    );
    assert_eq!(
        invoke(&mut vm, element, "data", &[script])?.text()?,
        "var a = 1;"
    );
    for (query, count) in [
        ("p:contains(k)", 0),
        ("script:containsData(k)", 1),
        ("script:containsData(f\\(k)", 1),
        ("script:containsData(f\\(k\\))", 1),
        ("script:containsData(f(k))", 1),
        ("script:containsData(\\\\d)", 1),
        ("script:containsData(var), script:containsData(f\\()", 2),
        ("script:containsData(var):containsData(= 1)", 1),
        ("script:containsData(var):containsData(k)", 0),
        ("p:contains(z)", 1),
        ("p:contains(it\\'s \\(z)", 1),
        ("p:containsOwn(\\(z\\))", 1),
        ("p:matches(\\(z)", 1),
    ] {
        let found = pick(&mut vm, query)?;
        assert_eq!(vm.get(&found)?.items.len(), count, "{query}");
    }
    Ok(())
}

#[test]
fn an_answer_nobody_reads_is_never_fetched() -> Result<()> {
    struct Web(std::cell::Cell<usize>);
    impl crate::Host for Web {
        fn get(&self, _: &url::Url, _: &crate::Headers, _: &AtomicBool) -> Result<crate::Response> {
            self.0.set(self.0.get() + 1);
            Ok(crate::Response {
                status: 200,
                headers: Default::default(),
                body: "page".into(),
            })
        }
    }
    let web = Web(Default::default());
    let mut vm = blank();
    vm.host = Some(&web);
    vm.held = true;
    let call = vm.alloc("Lokhttp3/Call;")?;
    let ask = |vm: &mut Vm, url: &str| {
        let request = vm.object("Lokhttp3/Request;", "url", S(url.into()))?;
        vm.set(&call, "request", request)?;
        vm.exchange(&call, false)
    };
    let read = ask(&mut vm, "https://a.test/post")?;
    let picture = ask(&mut vm, "https://b.test/1.png")?;
    assert_eq!(web.0.get(), 0);
    let body = invoke(&mut vm, "Lokhttp3/Response;", "body", &[read.clone()])?;
    assert_eq!(
        invoke(&mut vm, "Lokhttp3/ResponseBody;", "string", &[body])?.text()?,
        "page"
    );
    assert_eq!(web.0.get(), 1);
    assert!(!vm.get(&read)?.fields.contains_key("held"));
    invoke(&mut vm, "Lokhttp3/Response;", "close", &[picture.clone()])?;
    let asked = invoke(&mut vm, "Lokhttp3/Response;", "request", &[picture.clone()])?;
    assert_eq!(
        vm.field(&asked, "url", "url")?.text()?,
        "https://b.test/1.png"
    );
    assert!(vm.get(&picture)?.fields.contains_key("held"));
    assert_eq!(web.0.get(), 1);
    // A caller that needs the status asks after all.
    ask(&mut vm, "https://b.test/2.png")?;
    vm.exchange(&call, true)?;
    assert_eq!(web.0.get(), 2);
    Ok(())
}

#[test]
fn a_request_that_names_no_agent_goes_out_with_the_applications() -> Result<()> {
    struct Web(std::cell::RefCell<Vec<String>>, Option<&'static str>);
    impl crate::Host for Web {
        fn user_agent(&self) -> Option<&str> {
            self.1
        }
        fn get(
            &self,
            _: &url::Url,
            sent: &crate::Headers,
            _: &AtomicBool,
        ) -> Result<crate::Response> {
            let agents = sent
                .iter()
                .filter(|(key, _)| key.eq_ignore_ascii_case("user-agent"));
            let agents: Vec<_> = agents.map(|(_, value)| value.as_str()).collect();
            self.0.borrow_mut().push(agents.join("|"));
            Ok(crate::Response {
                status: 200,
                headers: Default::default(),
                body: vec![],
            })
        }
    }
    for (known, expected) in [(Some("App/1"), "App/1"), (None, "Mozilla/5.0 (Linux")] {
        let web = Web(Default::default(), known);
        let mut vm = blank();
        vm.host = Some(&web);
        let call = vm.alloc("Lokhttp3/Call;")?;
        let request = vm.object("Lokhttp3/Request;", "url", S("https://a.test/".into()))?;
        vm.set(&call, "request", request.clone())?;
        vm.exchange(&call, true)?;
        let own = vm.object("Lokhttp3/Headers;", "user-agent", S("Own/2".into()))?;
        vm.set(&request, "headers", own)?;
        vm.exchange(&call, true)?;
        let sent = web.0.borrow();
        assert!(sent[0].starts_with(expected), "{sent:?}");
        assert_eq!(sent[1], "Own/2");
    }
    Ok(())
}

#[test]
fn numbers_text_and_encoded_bytes() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 65536;
    let abs = |shorty: &str| Member {
        shorty: Some(shorty.into()),
        ..Member::host("Ljava/lang/Math;", "abs")
    };
    assert_eq!(vm.host(&abs("II"), &[N(-3)], 0)?, N(3));
    assert_eq!(vm.host(&abs("JJ"), &[N(-3), N(0)], 0)?, N(3));
    let double = N((-1.5f64).to_bits() as i64);
    assert_eq!(
        vm.host(&abs("DD"), &[double, N(0)], 0)?,
        N(1.5f64.to_bits() as i64)
    );
    let text = "Lkotlin/text/StringsKt;";
    let hex = invoke(&mut vm, text, "toIntOrNull", &[S("ff".into()), N(16)])?;
    assert_eq!(vm.field(&hex, "value", "value")?, &N(255));
    assert_eq!(
        invoke(&mut vm, text, "toIntOrNull", &[S("ff".into())])?,
        N(0)
    );
    let args = [S("a가b".into()), N(1), N(2)];
    let part = invoke(&mut vm, "Ljava/lang/CharSequence;", "subSequence", &args)?;
    assert_eq!(part.text()?, "가");
    let codec = vm.object("Lkotlin/io/encoding/Base64;", "name", S("Default".into()))?;
    let args = [codec, S("aGk=".into()), N(0), N(0), N(6), N(0)];
    let bytes = invoke(
        &mut vm,
        "Lkotlin/io/encoding/Base64;",
        "decode$default",
        &args,
    )?;
    assert_eq!(
        invoke(&mut vm, text, "decodeToString", &[bytes])?.text()?,
        "hi"
    );
    Ok(())
}

#[test]
fn small_collection_helpers_and_unusual_element_ids() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 65536;
    vm.steps = 4096;
    let arrays = "Lkotlin/collections/ArraysKt;";
    let letters = vm.collection("[C", vec![N(97), N(98)])?;
    let turned = invoke(&mut vm, arrays, "reversed", &[letters])?;
    let first = vm.get(&turned)?.items[0].clone();
    assert_eq!(&*vm.get(&first)?.class, "Ljava/lang/Character;");
    assert_eq!(vm.field(&first, "value", "letter")?, &N(98));
    let lists = "Lkotlin/collections/CollectionsKt;";
    for (items, expected) in [(vec![], N(0)), (vec![N(5)], N(5)), (vec![N(5), N(6)], N(0))] {
        let list = vm.collection("Ljava/util/ArrayList;", items)?;
        assert_eq!(invoke(&mut vm, lists, "singleOrNull", &[list])?, expected);
    }
    for (class, base, expected) in [
        ("[Ljava/util/ArrayList;", "[Ljava/lang/Iterable;", true),
        ("[Ljava/lang/String;", "[Ljava/lang/Object;", true),
        ("[C", "[Ljava/lang/Object;", false),
        ("[Ljava/util/ArrayList;", "[Ljava/lang/String;", false),
    ] {
        assert_eq!(vm.dex.derives(class, base), expected, "{class} {base}");
    }
    let ty = "Lkotlin/sequences/SequencesKt;";
    let none = invoke(&mut vm, ty, "emptySequence", &[])?;
    assert!(vm.get(&none)?.items.is_empty());
    let one = invoke(&mut vm, ty, "sequenceOf", &[S("a".into())])?;
    let list = invoke(&mut vm, ty, "toList", &[one])?;
    assert_eq!(vm.get(&list)?.items, [S("a".into())]);
    assert!(vm
        .dex
        .derives(&vm.get(&list)?.class, "Ljava/lang/Iterable;"));
    let args = [
        N(2f64.to_bits() as i64),
        N(0),
        N(10f64.to_bits() as i64),
        N(0),
    ];
    let power = invoke(&mut vm, "Ljava/lang/Math;", "pow", &args)?;
    assert_eq!(f64::from_bits(power.num()? as u64), 1024.0);
    let boxed = vm.object("Ljava/lang/Integer;", "value", N(7))?;
    let text = invoke(&mut vm, "Ljava/lang/String;", "valueOf", &[boxed])?;
    assert_eq!(text.text()?, "7");
    assert_eq!(date_pattern("dd LLLL yyyy")?, "%d %B %Y");
    let html = r#"<p id="a:b.c">1</p><p id="plain">2</p>"#;
    let args = [S(html.into()), S("https://site.test/".into())];
    let doc = invoke(&mut vm, "Lorg/jsoup/Jsoup;", "parse", &args)?;
    let page = "Lorg/jsoup/nodes/Document;";
    let mixed = [S("<p id=m>one<b>two</b>three</p>".into())];
    let mixed = invoke(&mut vm, "Lorg/jsoup/Jsoup;", "parse", &mixed)?;
    let mixed = invoke(&mut vm, page, "getElementById", &[mixed, S("m".into())])?;
    let texts = invoke(&mut vm, "Lorg/jsoup/nodes/Element;", "textNodes", &[mixed])?;
    assert_eq!(vm.get(&texts)?.items.len(), 2);
    for (id, found) in [("a:b.c", true), ("plain", true), ("a\"] p", false)] {
        let node = invoke(
            &mut vm,
            page,
            "getElementById",
            &[doc.clone(), S(id.into())],
        )?;
        assert_eq!(node != N(0), found, "{id}");
    }
    Ok(())
}

#[test]
fn rows_keep_their_cells_and_text_branches_stay_apart() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 20;
    vm.steps = 4096;
    let html = "<table><tbody><tr><td>1</td><td><a href=/a>A</a></td></tr></tbody></table>\
                <h3>Plot</h3><p>story</p><h3>Cast</h3><p>names</p>";
    let args = [S(html.into()), S("https://site.test/".into())];
    let doc = invoke(&mut vm, "Lorg/jsoup/Jsoup;", "parse", &args)?;
    let page = "Lorg/jsoup/nodes/Document;";
    let element = "Lorg/jsoup/nodes/Element;";
    let table = invoke(
        &mut vm,
        page,
        "selectFirst",
        &[doc.clone(), S("table".into())],
    )?;
    let row = invoke(&mut vm, element, "selectFirst", &[table, S("tr".into())])?;
    for (query, count) in [
        ("td", 2),
        ("> td", 2),
        ("td:nth-child(2) a", 1),
        ("body", 0),
    ] {
        let hits = invoke(&mut vm, element, "select", &[row.clone(), S(query.into())])?;
        assert_eq!(vm.get(&hits)?.items.len(), count, "{query}");
    }
    let link = invoke(&mut vm, element, "selectFirst", &[row, S("a".into())])?;
    let link = invoke(&mut vm, element, "absUrl", &[link, S("href".into())])?;
    assert_eq!(link.text()?, "https://site.test/a");
    let query = S("h3:contains(cast) + p, h3:contains(plot) + p".into());
    let both = invoke(&mut vm, page, "select", &[doc.clone(), query.clone()])?;
    assert_eq!(vm.get(&both)?.items.len(), 2);
    let first = invoke(&mut vm, page, "selectFirst", &[doc, query])?;
    assert_eq!(
        invoke(
            &mut vm,
            "Lorg/jsoup/nodes/Element;",
            "text",
            &[first.clone()]
        )?
        .text()?,
        "story"
    );
    Ok(())
}

#[test]
fn select_counts_its_own_element_and_script_text_stays_as_written() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 20;
    vm.steps = 4096;
    let html = r#"<main><div class="card big" x-data="{ items: 1 }"><div><a href=/a>A</a></div></div>
                  <script>v = '<iframe src="/e?a&b"></iframe>';</script></main>"#;
    let args = [S(html.into()), S("https://site.test/".into())];
    let doc = invoke(&mut vm, "Lorg/jsoup/Jsoup;", "parse", &args)?;
    let page = "Lorg/jsoup/nodes/Document;";
    let element = "Lorg/jsoup/nodes/Element;";
    let args = [doc.clone(), S("main > div".into())];
    let card = invoke(&mut vm, page, "selectFirst", &args)?;
    for (query, count, own) in [
        ("[x-data*=items]", 1, true),
        ("div", 2, true),
        ("div.card, a", 2, true),
        ("div.small", 0, false),
        ("div:contains(A)", 2, true),
        ("div:contains(B)", 0, false),
        ("main > div", 0, false),
        ("main a", 0, false),
        ("div a", 1, false),
        ("> div", 1, false),
        ("a", 1, false),
    ] {
        let args = [card.clone(), S(query.into())];
        let hits = invoke(&mut vm, element, "select", &args)?;
        let hits = &vm.get(&hits)?.items;
        assert_eq!(hits.len(), count, "{query}");
        assert_eq!(hits.first() == Some(&card), own, "{query}");
    }
    let script = invoke(&mut vm, page, "selectFirst", &[doc, S("script".into())])?;
    let data = invoke(&mut vm, element, "data", &[script])?;
    assert_eq!(data.text()?, r#"v = '<iframe src="/e?a&b"></iframe>';"#);
    Ok(())
}

#[test]
fn finds_in_arrays_and_drops_the_end_of_text() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 4096;
    let list = vm.collection("[Ljava/lang/String;", vec![S("a".into()), S("b".into())])?;
    let arrays = "Lkotlin/collections/ArraysKt;";
    for (item, at) in [("b", 1), ("c", -1)] {
        let args = [list.clone(), S(item.into())];
        assert_eq!(invoke(&mut vm, arrays, "indexOf", &args)?, N(at));
    }
    for (count, left) in [(0, "abc"), (2, "a"), (9, "")] {
        let args = [S("abc".into()), N(count)];
        let text = invoke(&mut vm, "Lkotlin/text/StringsKt;", "dropLast", &args)?;
        assert_eq!(text.text()?, left);
    }
    for (text, yes) in [(S("TRUE".into()), 1), (S("1".into()), 0), (N(0), 0)] {
        let found = invoke(&mut vm, "Ljava/lang/Boolean;", "parseBoolean", &[text])?;
        assert_eq!(found, N(yes));
    }
    Ok(())
}

#[test]
fn an_element_is_found_again_without_paying_for_the_page_each_time() -> Result<()> {
    const ELEMENT: &str = "Lorg/jsoup/nodes/Element;";
    let mut vm = blank();
    vm.steps = 1_000_000;
    let html = format!(
        "<i>{}</i>{}",
        "x".repeat(200_000),
        "<a class=\"k\">t</a>".repeat(60)
    );
    vm.bytes = html.len() * 12;
    let doc = invoke(&mut vm, "Lorg/jsoup/Jsoup;", "parse", &[S(html.into())])?;
    let links = invoke(
        &mut vm,
        "Lorg/jsoup/nodes/Document;",
        "select",
        &[doc, S("a".into())],
    )?;
    let links = vm.copy_items(&links)?;
    assert_eq!(links.len(), 60);
    for link in &links {
        let args = [link.clone(), S("a.k".into())];
        assert_eq!(&invoke(&mut vm, ELEMENT, "selectFirst", &args)?, link);
    }
    for pair in links.windows(2) {
        let next = invoke(&mut vm, ELEMENT, "nextElementSibling", &pair[..1])?;
        let next = invoke(&mut vm, ELEMENT, "documentPosition", &[next])?;
        let same = invoke(&mut vm, ELEMENT, "documentPosition", &pair[1..])?;
        assert_eq!(next, same);
    }
    vm.bytes = 100_000;
    let args = [links[0].clone(), S("a.k".into())];
    assert_eq!(invoke(&mut vm, ELEMENT, "selectFirst", &args)?, links[0]);
    Ok(())
}

#[test]
fn a_field_the_platform_does_not_have_is_a_guest_exception() -> Result<()> {
    let mut vm = blank();
    let token = vm.object("Ljava/lang/Class;", "name", S(MANGA.into()))?;
    let args = [token, S("DROPPED".into())];
    let missing = invoke(&mut vm, "Ljava/lang/Class;", "getField", &args).unwrap_err();
    let thrown = missing.downcast_ref::<GuestException>().context("thrown")?;
    assert_eq!(thrown.class(), "Ljava/lang/NoSuchFieldException;");
    assert!(vm.dex.derives(thrown.class(), "Ljava/lang/Exception;"));
    Ok(())
}

#[test]
fn numbers_the_shared_extension_library_formats() -> Result<()> {
    let mut vm = blank();
    const FORMAT: &str = "Ljava/text/NumberFormat;";
    let format = invoke(&mut vm, FORMAT, "getIntegerInstance", &[N(0)])?;
    for (n, text) in [
        (0, "0"),
        (999, "999"),
        (1000, "1,000"),
        (-1234567, "-1,234,567"),
    ] {
        let out = invoke(&mut vm, FORMAT, "format", &[format.clone(), N(n), N(0)])?;
        assert_eq!(out.text()?, text);
    }
    let bits = |f: f64| N(f.to_bits() as i64);
    let math = "Lkotlin/math/MathKt;";
    let cut = invoke(&mut vm, math, "truncate", &[bits(-2.7), N(0)])?;
    assert_eq!(cut, bits(-2.0));
    let double = "Ljava/lang/Double;";
    let parsed = invoke(&mut vm, double, "parseDouble", &[S("12.5".into())])?;
    assert_eq!(parsed, bits(12.5));
    let bad = invoke(&mut vm, double, "parseDouble", &[S("x".into())]).unwrap_err();
    assert!(bad.downcast_ref::<GuestException>().is_some());
    Ok(())
}

#[test]
fn small_calls_newer_packages_make() -> Result<()> {
    let mut vm = blank();
    let mut list = |n: &[i64]| vm.collection("Ljava/util/List;", n.iter().map(|n| N(*n)).collect());
    let (a, b) = (list(&[1, 2, 3])?, list(&[4, 5])?);
    let kt = "Lkotlin/collections/CollectionsKt;";
    let pairs = invoke(&mut vm, kt, "zip", &[a, b])?;
    assert_eq!(vm.get(&pairs)?.items.len(), 2);
    let map = vm.alloc("Ljava/util/HashMap;")?;
    let put = [map.clone(), S("k".into()), N(7)];
    invoke(&mut vm, "Ljava/util/AbstractMap;", "put", &put)?;
    assert_eq!(
        invoke(&mut vm, "Ljava/util/Map;", "get", &[map, S("k".into())])?,
        N(7)
    );
    for (text, any) in [("a", 1), (" ", 0)] {
        let class = "Lorg/jsoup/nodes/Element;";
        let node = vm.object(class, "text", S(text.into()))?;
        assert_eq!(invoke(&mut vm, class, "hasText", &[node])?, N(any));
    }
    Ok(())
}

#[test]
fn boxed_values_and_ranges_follow_kotlin() -> Result<()> {
    let mut vm = blank();
    (vm.steps, vm.bytes) = (5000, 65536);
    let int = |vm: &mut Vm, n| vm.object("Ljava/lang/Integer;", "value", N(n));
    let set = vm.alloc("Ljava/util/HashSet;")?;
    for (n, added) in [(7, 1), (7, 0), (8, 1)] {
        let boxed = int(&mut vm, n)?;
        let add = invoke(&mut vm, "Ljava/util/HashSet;", "add", &[set.clone(), boxed])?;
        assert_eq!(add, N(added));
    }
    let map = vm.alloc("Ljava/util/concurrent/ConcurrentHashMap;")?;
    for value in [1, 2] {
        let key = int(&mut vm, 5)?;
        let put = [map.clone(), key, N(value)];
        invoke(
            &mut vm,
            "Ljava/util/concurrent/ConcurrentHashMap;",
            "put",
            &put,
        )?;
    }
    let key = int(&mut vm, 5)?;
    let get = [map.clone(), key];
    assert_eq!(invoke(&mut vm, "Ljava/util/Map;", "get", &get)?, N(2));
    assert_eq!(vm.get(&map)?.items.len(), 2);

    let ranges = "Lkotlin/ranges/RangesKt;";
    let ends = |vm: &mut Vm, range: &V| -> Result<Vec<i64>> {
        let part = |name| invoke(vm, "Lkotlin/ranges/IntProgression;", name, &[range.clone()]);
        let parts = ["getFirst", "getLast", "getStep"].map(part);
        parts.into_iter().map(|part| part?.num()).collect()
    };
    let down = invoke(&mut vm, ranges, "downTo", &[N(9), N(0)])?;
    assert_eq!(ends(&mut vm, &down)?, [9, 0, -1]);
    let down = invoke(&mut vm, ranges, "step", &[down, N(4)])?;
    assert_eq!(ends(&mut vm, &down)?, [9, 1, -4]);
    let up = invoke(&mut vm, ranges, "reversed", &[down])?;
    assert_eq!(ends(&mut vm, &up)?, [1, 9, 4]);
    let none = invoke(&mut vm, ranges, "until", &[N(3), N(3)])?;
    assert_eq!(ends(&mut vm, &none)?, [3, 2, 1]);
    Ok(())
}

#[test]
fn java_time_reads_optional_parts_defaults_and_week_days() -> Result<()> {
    let mut vm = blank();
    (vm.steps, vm.bytes) = (5000, 65536);
    let formatter = "Ljava/time/format/DateTimeFormatter;";
    let read = |vm: &mut Vm, pattern: &str, text: &str, defaults: &[(&str, i64)]| -> Result<i64> {
        let class = "Ljava/time/LocalDateTime;";
        let made = invoke(vm, formatter, "ofPattern", &[S(pattern.into())])?;
        for (field, value) in defaults {
            vm.edit(&made)?
                .items
                .extend([S((*field).into()), N(*value)]);
        }
        let at = invoke(vm, class, "parse", &[S(text.into()), made])?;
        vm.field(&at, "ms", "time")?.num()
    };
    let nested = "yyyy-MM-dd[ HH:mm[:ss]]";
    let midnight = [("HOUR_OF_DAY", 0), ("MINUTE_OF_HOUR", 0)];
    let day = 1_735_689_600_000;
    assert_eq!(
        read(&mut vm, nested, "2025-01-01 01:02:03", &[])?,
        day + 3_723_000
    );
    assert_eq!(
        read(&mut vm, nested, "2025-01-01 01:02", &[])?,
        day + 3_720_000
    );
    assert_eq!(read(&mut vm, nested, "2025-01-01", &midnight)?, day);
    assert!(read(&mut vm, "yyyy-MM-dd HH:mm", "25-01-01 01:02", &[]).is_err());
    let date = vm.object("Ljava/time/LocalDate;", "ms", N(day))?;
    let week_day = invoke(&mut vm, "Ljava/time/LocalDate;", "getDayOfWeek", &[date])?;
    assert_eq!(vm.field(&week_day, "name", "day")?, &S("WEDNESDAY".into()));
    let number = invoke(&mut vm, "Ljava/time/DayOfWeek;", "getValue", &[week_day])?;
    assert_eq!(number, N(3));
    Ok(())
}

#[test]
fn aes_matches_published_vectors_and_reports_bad_input() -> Result<()> {
    let mut vm = blank();
    (vm.steps, vm.bytes) = (5000, 1 << 20);
    let hex = |vm: &mut Vm, text: &str| {
        let bytes = text.as_bytes().chunks(2);
        let bytes = bytes.map(|b| u8::from_str_radix(std::str::from_utf8(b).unwrap(), 16).unwrap());
        let bytes = bytes.map(|b| N(b as i8 as i64)).collect();
        vm.collection("[B", bytes)
    };
    let cipher = "Ljavax/crypto/Cipher;";
    let run = |vm: &mut Vm, name: &str, operation, iv: &str, data: &str| -> Result<String> {
        let key = hex(vm, "2b7e151628aed2a6abf7158809cf4f3c")?;
        let (iv, data) = (hex(vm, iv)?, hex(vm, data)?);
        let spec = vm.alloc("Ljavax/crypto/spec/SecretKeySpec;")?;
        let args = [spec.clone(), key, S("AES".into())];
        invoke(vm, "Ljavax/crypto/spec/SecretKeySpec;", "<init>", &args)?;
        let start = vm.alloc("Ljavax/crypto/spec/IvParameterSpec;")?;
        let args = [start.clone(), iv];
        invoke(vm, "Ljavax/crypto/spec/IvParameterSpec;", "<init>", &args)?;
        let made = invoke(vm, cipher, "getInstance", &[S(name.into())])?;
        invoke(
            vm,
            cipher,
            "init",
            &[made.clone(), N(operation), spec, start],
        )?;
        let out = invoke(vm, cipher, "doFinal", &[made, data])?;
        let out = vm.get(&out)?.items.iter();
        Ok(out
            .map(|b| format!("{:02x}", b.num().unwrap() as u8))
            .collect())
    };
    // NIST SP 800-38A, F.2.1 and F.5.1.
    let plain = "6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e51";
    let iv = "000102030405060708090a0b0c0d0e0f";
    let cbc = "7649abac8119b246cee98e9b12e9197d5086cb9b507219ee95db113a917678b2";
    let counter = "f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff";
    let ctr = "874d6191b620e3261bef6864990db6ce9806f66b7970fdff8617187bb9fffdff";
    assert_eq!(run(&mut vm, "AES/CBC/NoPadding", 1, iv, plain)?, cbc);
    assert_eq!(run(&mut vm, "AES/CBC/NoPadding", 2, iv, cbc)?, plain);
    assert_eq!(run(&mut vm, "AES/CTR/NoPadding", 2, counter, ctr)?, plain);
    let padded = run(&mut vm, "AES/CBC/PKCS5Padding", 1, iv, "010203")?;
    assert_eq!(padded.len(), 32);
    assert_eq!(
        run(&mut vm, "AES/CBC/PKCS7Padding", 2, iv, &padded)?,
        "010203"
    );
    for (name, iv, data) in [
        ("AES/CBC/PKCS5Padding", iv, cbc),
        ("AES/CBC/PKCS5Padding", iv, "0102"),
        ("AES/CBC/PKCS5Padding", "01", cbc),
        ("AES/GCM/NoPadding", iv, cbc),
    ] {
        let error = run(&mut vm, name, 2, iv, data).unwrap_err();
        assert!(error.downcast_ref::<GuestException>().is_some(), "{error}");
    }
    Ok(())
}

#[test]
fn text_tests_combine_and_removed_elements_leave_the_document() -> Result<()> {
    let mut vm = blank();
    (vm.steps, vm.bytes) = (20_000, 1 << 20);
    let html = r#"<div class="a"><b>Author</b><span>One</span></div>
        <div class="a"><b>Artist</b><span>Two</span><i>ad</i></div>
        <p>Status</p><u>x</u><p>Open</p>"#;
    let (document, element) = ("Lorg/jsoup/nodes/Document;", "Lorg/jsoup/nodes/Element;");
    let elements = "Lorg/jsoup/select/Elements;";
    let doc = vm.object(document, "source", S(html.into()))?;
    let texts = |vm: &mut Vm, node: &V, query: &str| -> Result<String> {
        let class = vm.get(node)?.class.clone();
        let found = invoke(vm, &class, "select", &[node.clone(), S(query.into())])?;
        let text = invoke(vm, elements, "text", &[found])?;
        Ok(text.text()?.to_owned())
    };
    for (query, expected) in [
        (
            ".a:has(b:contains(artist)):not(:contains(nothing)) span:contains(tw)",
            "Two",
        ),
        ("div:has(b:matchesOwn(^Au)) span", "One"),
        ("p:contains(status) ~ p", "Open"),
        (
            "b:contains(author) + span:contains(one), u:contains(x)",
            "One x",
        ),
    ] {
        assert_eq!(texts(&mut vm, &doc, query)?, expected, "{query}");
    }
    let args = [doc.clone(), S(".a:contains(two)".into())];
    let row = invoke(&mut vm, document, "selectFirst", &args)?;
    let ads = invoke(&mut vm, element, "select", &[row.clone(), S("i".into())])?;
    invoke(&mut vm, elements, "remove", &[ads])?;
    assert_eq!(
        invoke(&mut vm, element, "text", &[row.clone()])?,
        S("ArtistTwo".into())
    );
    assert_eq!(texts(&mut vm, &row, "b, span, i")?, "Artist Two");
    let bold = invoke(
        &mut vm,
        document,
        "select",
        &[doc.clone(), S("b, i".into())],
    )?;
    for node in vm.copy_items(&bold)? {
        invoke(&mut vm, element, "remove", &[node])?;
    }
    assert_eq!(texts(&mut vm, &doc, ".a")?, "One Two");
    // A node found before the removal still has its neighbours.
    let parent = invoke(&mut vm, element, "parent", &[row])?;
    assert_ne!(parent, N(0));
    Ok(())
}

#[test]
fn zoned_times_keep_their_zone_and_dates_compare_by_value() -> Result<()> {
    let mut vm = blank();
    (vm.steps, vm.bytes) = (5000, 65536);
    let formatter = "Ljava/time/format/DateTimeFormatter;";
    let zoned = "Ljava/time/ZonedDateTime;";
    let read = invoke(
        &mut vm,
        formatter,
        "ofPattern",
        &[S("HH:mm dd/MM/yyyy Z".into())],
    )?;
    let text = S("01:30 31/03/2025 +0900".into());
    let at = invoke(&mut vm, zoned, "parse", &[text, read])?;
    assert_eq!(vm.field(&at, "instant", "time")?, &N(1_743_352_200_000));
    let seoul = invoke(
        &mut vm,
        "Ljava/time/ZoneId;",
        "of",
        &[S("Asia/Seoul".into())],
    )?;
    let instant = invoke(&mut vm, zoned, "toInstant", &[at])?;
    let at = invoke(
        &mut vm,
        "Ljava/time/Instant;",
        "atZone",
        &[instant.clone(), seoul.clone()],
    )?;
    let at = invoke(&mut vm, zoned, "minusMonths", &[at, N(1), N(0)])?;
    let day = vm.constant("Ljava/time/temporal/ChronoUnit;", "DAYS")?;
    let at = invoke(&mut vm, zoned, "truncatedTo", &[at, day])?;
    let show = invoke(
        &mut vm,
        formatter,
        "ofPattern",
        &[S("yyyy-MM-dd HH:mm z".into())],
    )?;
    let text = invoke(&mut vm, zoned, "format", &[at.clone(), show.clone()])?;
    assert_eq!(text, S("2025-02-28 00:00 KST".into()));
    let show = invoke(&mut vm, formatter, "withZone", &[show, seoul])?;
    let text = invoke(&mut vm, formatter, "format", &[show, instant])?;
    assert_eq!(text, S("2025-03-31 01:30 KST".into()));
    let month = "Ljava/time/YearMonth;";
    let from = invoke(&mut vm, month, "from", &[at])?;
    let of = invoke(&mut vm, month, "of", &[N(2025), N(2)])?;
    assert_eq!(
        invoke(&mut vm, month, "lengthOfMonth", std::slice::from_ref(&of))?,
        N(28)
    );
    let equal = "Lkotlin/jvm/internal/Intrinsics;";
    assert_eq!(invoke(&mut vm, equal, "areEqual", &[from, of])?, N(1));
    Ok(())
}

#[test]
fn a_state_set_on_a_filter_is_the_one_shown_and_changed() -> Result<()> {
    let mut vm = blank();
    let class = "Leu/kanade/tachiyomi/source/model/Filter$TriState;";
    let filter = vm.alloc(class)?;
    invoke(
        &mut vm,
        class,
        "<init>",
        &[filter.clone(), S("Genre".into()), N(0)],
    )?;
    let one = invoke(&mut vm, "Ljava/lang/Integer;", "valueOf", &[N(1)])?;
    invoke(&mut vm, class, "setState", &[filter.clone(), one])?;
    let list = vm.collection("Ljava/util/List;", vec![filter.clone()])?;
    let shown = vm.filter_json(&list, 0, &mut 4096)?;
    assert_eq!(
        (&shown[0]["state"], &shown[0]["included"]),
        (&1.into(), &true.into())
    );
    let change = serde_json::json!([{"name":"Genre","type":"TriStateFilter","stateInt":2}]);
    vm.apply_filters(&list, &change, 0)?;
    let state = invoke(&mut vm, class, "getState", &[filter])?;
    assert_eq!(vm.field(&state, "value", "state")?, &N(2));
    Ok(())
}

#[test]
fn a_nullable_codec_describes_what_it_holds() -> Result<()> {
    let mut vm = blank();
    let element = vm.alloc("Lkotlinx/serialization/internal/StringSerializer;")?;
    let codecs = "Lkotlinx/serialization/builtins/BuiltinSerializersKt;";
    let list = invoke(&mut vm, codecs, "ListSerializer", &[element])?;
    let nullable = invoke(&mut vm, codecs, "getNullable", std::slice::from_ref(&list))?;
    let descriptor = "Lkotlinx/serialization/descriptors/SerialDescriptor;";
    for (codec, expected) in [(list, 0), (nullable, 1)] {
        let made = invoke(
            &mut vm,
            "Lkotlinx/serialization/KSerializer;",
            "getDescriptor",
            &[codec],
        )?;
        let one = std::slice::from_ref(&made);
        assert_eq!(invoke(&mut vm, descriptor, "isNullable", one)?, N(expected));
        assert_eq!(invoke(&mut vm, descriptor, "getElementsCount", one)?, N(1));
    }
    Ok(())
}

#[test]
fn single_byte_text_and_attribute_patterns() -> Result<()> {
    let mut vm = blank();
    (vm.steps, vm.bytes) = (50_000, 1 << 20);
    let latin = vm.object("Ljava/nio/charset/Charset;", "name", S("ISO-8859-1".into()))?;
    let text = S("caf\u{e9}\u{ac00}".into());
    let bytes = invoke(&mut vm, "Ljava/lang/String;", "getBytes", &[text, latin])?;
    assert_eq!(vm.get(&bytes)?.items[3..], [N(-23), N(b'?'.into())]);
    let html = r#"<a href="/ch/12;v">one</a><a href="/about">two</a>"#;
    let document = "Lorg/jsoup/nodes/Document;";
    let doc = vm.object(document, "source", S(html.into()))?;
    let found = invoke(
        &mut vm,
        document,
        "select",
        &[doc, S(r"a[href~=/ch/\d+]".into())],
    )?;
    let text = invoke(&mut vm, "Lorg/jsoup/select/Elements;", "text", &[found])?;
    assert_eq!(text, S("one".into()));
    Ok(())
}

#[test]
fn a_refused_picture_shows_the_next_address_asked() -> Result<()> {
    let mut vm = blank();
    let call = vm.alloc("Lokhttp3/Call;")?;
    let mut asked = vec![];
    for url in [
        "https://a.test/1.jpg",
        "https://a.test/1.jpg",
        "https://b.test/1.jpg",
    ] {
        asked.push(vm.object("Lokhttp3/Request;", "url", S(url.into()))?);
    }
    let ask = |vm: &mut Vm, at: usize| {
        vm.set(&call, "request", asked[at].clone())?;
        vm.exchange(&call, false)
    };
    vm.refused = Some((0, vec![]));
    assert!(ask(&mut vm, 0).is_err_and(|e| e.is::<GuestException>()));
    vm.refused = Some((503, vec![]));
    for at in [0, 1] {
        let answer = ask(&mut vm, at)?;
        assert_eq!(vm.field(&answer, "code", "status")?, &N(503));
    }
    assert!(ask(&mut vm, 2).is_err_and(|e| e.is::<crate::pace::Paced>()));
    assert_eq!(vm.refused.map(|(_, asked)| asked.len()), Some(3));
    Ok(())
}

#[test]
fn a_picture_to_draw_on_is_left_to_the_application_whatever_its_scheme() -> Result<()> {
    for (url, drawn) in [
        ("https://a.test/1.jpg", true),
        ("http://a.test/1.jpg", true),
        ("http://a.test/1.jpg", false),
    ] {
        let mut vm = blank();
        let call = vm.alloc("Lokhttp3/Call;")?;
        let request = vm.object("Lokhttp3/Request;", "url", S(url.into()))?;
        vm.set(&call, "request", request)?;
        if drawn {
            let mut drawing = crate::graphics::Drawing::default();
            drawing.url = url.into();
            vm.graphics = Some(drawing);
        }
        let asked = vm.exchange(&call, false).unwrap_err().to_string();
        let expected = if drawn {
            "host drawing required"
        } else {
            "invalid HTTPS URL"
        };
        assert_eq!(asked, expected, "{url}");
    }
    Ok(())
}

#[test]
fn a_package_class_inherits_the_calls_of_the_first_class_outside_it() -> Result<()> {
    const MID: &str = "Lguest/Mid;";
    let program = Program::inheriting(&[(MID, HTTP), ("Lguest/Leaf;", MID), ("Lguest/Own;", MID)]);
    let program: &'static Program = Box::leak(Box::new(program));
    assert_eq!(program.outside("Lguest/Leaf;"), HTTP);
    assert_eq!(program.outside("Ljava/util/List;"), "Ljava/util/List;");
    let mut vm = fixture(program, Box::leak(Box::new(AtomicBool::new(false))));
    let unit = &program.units[0];
    let source = vm.alloc("Lguest/Leaf;")?;
    let ask = |vm: &mut Vm, class: &str, name: &str| {
        vm.execute(
            unit,
            &Member::host(class, name),
            std::slice::from_ref(&source),
            0,
        )
    };
    for class in [MID, "Lguest/Leaf;", HTTP] {
        assert_eq!(ask(&mut vm, class, "getVersionId")?, N(1));
        let network = ask(&mut vm, class, "getNetwork")?;
        let network = vm.get(&network)?.class.clone();
        assert_eq!(&*network, "Leu/kanade/tachiyomi/network/NetworkHelper;");
        let builder = ask(&mut vm, class, "headersBuilder")?;
        assert_eq!(&*vm.get(&builder)?.class, "Lokhttp3/Headers$Builder;");
        let headers = ask(&mut vm, class, "getHeaders")?;
        assert_eq!(&*vm.get(&headers)?.class, "Lokhttp3/Headers;");
        let client = ask(&mut vm, class, "getClient")?;
        assert_eq!(&*vm.get(&client)?.class, "Lokhttp3/OkHttpClient;");
    }
    let missing = ask(&mut vm, MID, "noSuchCall").unwrap_err().to_string();
    assert!(missing.contains("HttpSource;.noSuchCall"), "{missing}");
    vm.set(&source, "inheritedSourceId", N(42))?;
    assert_eq!(ask(&mut vm, MID, "getId")?, N(42));
    Ok(())
}

#[test]
fn a_primitive_array_is_taken_as_a_list_of_boxes() -> Result<()> {
    const ARRAYS: &str = "Lkotlin/collections/ArraysKt;";
    let mut vm = blank();
    vm.bytes = 65536;
    let bytes = vm.collection("[B", vec![N(1), N(-2), N(3), N(4)])?;
    let unboxed = |vm: &mut Vm, list: &V| {
        let items = vm.copy_items(list)?;
        let each = items.iter().map(|v| {
            assert!(vm.dex.derives(&vm.get(v)?.class, "Ljava/lang/Number;"));
            invoke(
                vm,
                "Ljava/lang/Number;",
                "byteValue",
                std::slice::from_ref(v),
            )?
            .num()
        });
        each.collect::<Result<Vec<_>>>()
    };
    for (name, n, expected) in [
        ("take", 2, vec![1, -2]),
        ("drop", 1, vec![-2, 3, 4]),
        ("takeLast", 1, vec![4]),
        ("dropLast", 3, vec![1]),
        ("take", 9, vec![1, -2, 3, 4]),
    ] {
        let list = invoke(&mut vm, ARRAYS, name, &[bytes.clone(), N(n)])?;
        assert_eq!(unboxed(&mut vm, &list)?, expected, "{name}");
    }
    let texts = vm.collection(
        "[Ljava/lang/String;",
        vec![S("a".into()), N(0), S("b".into())],
    )?;
    let kept = invoke(&mut vm, ARRAYS, "filterNotNull", &[texts.clone()])?;
    assert_eq!(vm.copy_items(&kept)?, [S("a".into()), S("b".into())]);
    let taken = invoke(&mut vm, ARRAYS, "take", &[texts, N(1)])?;
    assert_eq!(vm.copy_items(&taken)?, [S("a".into())]);
    Ok(())
}

#[test]
fn calls_of_packages_built_without_shrinking() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 65536;
    vm.steps = 100000;
    for (class, base) in [
        (
            "Luy/kohesive/injekt/api/InjektScope;",
            "Luy/kohesive/injekt/api/InjektFactory;",
        ),
        ("Lkotlin/ranges/IntRange;", "Ljava/lang/Iterable;"),
        ("Lkotlin/collections/ArrayDeque;", "Ljava/util/Collection;"),
        ("Ljava/lang/Long;", "Ljava/lang/Comparable;"),
        ("Ljava/text/Collator;", "Ljava/util/Comparator;"),
        ("Ljavax/crypto/spec/SecretKeySpec;", "Ljava/security/Key;"),
        (
            "Lkotlinx/serialization/json/Json;",
            "Lkotlinx/serialization/StringFormat;",
        ),
        (
            "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
            "Lkotlinx/serialization/descriptors/SerialDescriptor;",
        ),
    ] {
        assert!(vm.dex.derives(class, base), "{class}");
    }
    let items = vm.collection(
        "[Ljava/lang/String;",
        vec![S("a".into()), S("b".into()), S("a".into())],
    )?;
    let set = invoke(
        &mut vm,
        "Lkotlin/collections/SetsKt;",
        "hashSetOf",
        &[items.clone()],
    )?;
    assert_eq!(vm.get(&set)?.items.len(), 2);
    assert!(vm.dex.derives(&vm.get(&set)?.class, "Ljava/util/HashSet;"));
    let list = invoke(&mut vm, "Lkotlin/collections/ArraysKt;", "toList", &[items])?;
    let steps = invoke(
        &mut vm,
        "Lkotlin/collections/CollectionsKt;",
        "zipWithNext",
        &[list.clone()],
    )?;
    assert_eq!(vm.get(&steps)?.items.len(), 2);
    let stream = invoke(&mut vm, "Ljava/util/List;", "parallelStream", &[list])?;
    let collector = invoke(&mut vm, "Ljava/util/stream/Collectors;", "toList", &[])?;
    let back = invoke(
        &mut vm,
        "Ljava/util/stream/Stream;",
        "collect",
        &[stream, collector],
    )?;
    assert_eq!(vm.get(&back)?.items.len(), 3);
    let elements = vm.collection("Lorg/jsoup/select/Elements;", vec![S("a".into())])?;
    assert_eq!(
        invoke(&mut vm, "Lorg/jsoup/select/Elements;", "size", &[elements])?,
        N(1)
    );
    let deque = vm.alloc("Lkotlin/collections/ArrayDeque;")?;
    invoke(
        &mut vm,
        "Lkotlin/collections/ArrayDeque;",
        "add",
        &[deque.clone(), N(7)],
    )?;
    assert_eq!(vm.get(&deque)?.items, [N(7)]);
    let re = vm.alloc("Lkotlin/text/Regex;")?;
    let pattern = S(r"[^\p{InHangul_Syllables}0-9a-z ]".into());
    invoke(
        &mut vm,
        "Lkotlin/text/Regex;",
        "<init>",
        &[re.clone(), pattern],
    )?;
    let given = [re, S("가a-B 힣!".into()), S("".into())];
    let kept = invoke(&mut vm, "Lkotlin/text/Regex;", "replace", &given)?;
    assert_eq!(kept.text()?, "가a 힣");
    let random = invoke(&mut vm, "Ljava/lang/Math;", "random", &[])?.num()?;
    assert!((0.0..1.0).contains(&f64::from_bits(random as u64)));

    let page = vm.alloc("Leu/kanade/tachiyomi/source/model/Page;")?;
    let given = [page.clone(), N(3), S("u".into()), N(0), N(0), N(12), N(0)];
    invoke(
        &mut vm,
        "Leu/kanade/tachiyomi/source/model/Page;",
        "<init>",
        &given,
    )?;
    assert_eq!(vm.get(&page)?.fields["url"], S("u".into()));
    assert_eq!(vm.get(&page)?.fields["imageUrl"], N(0));
    let given = [page.clone(), N(3), N(0), S("i".into()), N(0), N(10), N(0)];
    invoke(
        &mut vm,
        "Leu/kanade/tachiyomi/source/model/Page;",
        "<init>",
        &given,
    )?;
    assert_eq!(vm.get(&page)?.fields["url"], S("".into()));
    assert_eq!(vm.get(&page)?.fields["imageUrl"], S("i".into()));

    const BUILDER: &str = "Lokhttp3/Cookie$Builder;";
    let builder = vm.alloc(BUILDER)?;
    invoke(&mut vm, BUILDER, "<init>", &[builder.clone()])?;
    invoke(&mut vm, BUILDER, "name", &[builder.clone(), S("k".into())])?;
    invoke(&mut vm, BUILDER, "value", &[builder.clone(), S("v".into())])?;
    invoke(
        &mut vm,
        BUILDER,
        "hostOnlyDomain",
        &[builder.clone(), S("a.test".into())],
    )?;
    invoke(&mut vm, BUILDER, "secure", &[builder.clone()])?;
    invoke(
        &mut vm,
        BUILDER,
        "expiresAt",
        &[builder.clone(), N(1), N(0)],
    )?;
    let cookie = invoke(&mut vm, BUILDER, "build", &[builder])?;
    assert_eq!(
        invoke(&mut vm, "Lokhttp3/Cookie;", "name", &[cookie.clone()])?,
        S("k".into())
    );
    assert_eq!(
        invoke(&mut vm, "Lokhttp3/Cookie;", "value", &[cookie])?,
        S("v".into())
    );
    Ok(())
}

#[test]
fn a_calendar_reads_the_wall_clock_of_its_zone() -> Result<()> {
    let mut vm = blank();
    assert_eq!(crate::time::zone_shift("Asia/Seoul", 0)?, 9 * 3_600_000);
    assert!(crate::time::zone_shift("Nowhere/Else", 0).is_err());
    let zone = invoke(
        &mut vm,
        "Ljava/util/TimeZone;",
        "getTimeZone",
        &[S("Asia/Seoul".into())],
    )?;
    let seoul = invoke(&mut vm, "Ljava/util/Calendar;", "getInstance", &[zone])?;
    let utc = invoke(&mut vm, "Ljava/util/Calendar;", "getInstance", &[])?;
    // 1970-01-01 20:30 UTC is 05:30 the next day in Seoul.
    for calendar in [&seoul, &utc] {
        vm.set(calendar, "ms", N(20 * 3_600_000 + 30 * 60_000))?;
    }
    let mut read = |calendar: &V, field| {
        invoke(
            &mut vm,
            "Ljava/util/Calendar;",
            "get",
            &[calendar.clone(), N(field)],
        )
    };
    assert_eq!((read(&utc, 11)?, read(&utc, 5)?), (N(20), N(1)));
    assert_eq!(
        (read(&seoul, 11)?, read(&seoul, 5)?, read(&seoul, 7)?),
        (N(5), N(2), N(6))
    );
    Ok(())
}

#[test]
fn hmac_sha256_and_url_safe_base64() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 65536;
    let bytes = |vm: &mut Vm, text: &[u8]| {
        vm.collection("[B", text.iter().map(|b| N(*b as i8 as i64)).collect())
    };
    let key = bytes(&mut vm, b"Jefe")?;
    let spec = vm.alloc("Ljavax/crypto/spec/SecretKeySpec;")?;
    let given = [spec.clone(), key, S("HmacSHA256".into())];
    invoke(
        &mut vm,
        "Ljavax/crypto/spec/SecretKeySpec;",
        "<init>",
        &given,
    )?;
    let mac = invoke(
        &mut vm,
        "Ljavax/crypto/Mac;",
        "getInstance",
        &[S("HmacSHA256".into())],
    )?;
    invoke(&mut vm, "Ljavax/crypto/Mac;", "init", &[mac.clone(), spec])?;
    let data = bytes(&mut vm, b"what do ya want for nothing?")?;
    let sum = invoke(
        &mut vm,
        "Ljavax/crypto/Mac;",
        "doFinal",
        &[mac, data.clone()],
    )?;
    let data_items = vm.copy_items(&data)?;
    let data = vm.collection("Lokio/ByteString;", data_items)?;
    let key = vm.collection(
        "Lokio/ByteString;",
        b"Jefe".iter().map(|b| N(*b as i64)).collect(),
    )?;
    let okio = invoke(&mut vm, "Lokio/ByteString;", "hmacSha256", &[data, key])?;
    assert_eq!(vm.bytes_of(&sum)?, vm.bytes_of(&okio)?);
    let hex: String = vm
        .copy_items(&sum)?
        .iter()
        .map(|b| format!("{:02x}", b.num().unwrap() as u8))
        .collect();
    assert_eq!(
        hex,
        "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843"
    );
    assert!(invoke(
        &mut vm,
        "Ljavax/crypto/Mac;",
        "getInstance",
        &[S("HmacMD5".into())]
    )
    .is_err());
    let raw = vm.collection("Lokio/ByteString;", vec![N(0xfb), N(0xff), N(0xfe)])?;
    assert_eq!(
        invoke(&mut vm, "Lokio/ByteString;", "base64Url", &[raw.clone()])?.text()?,
        "-__-"
    );
    assert_eq!(
        invoke(&mut vm, "Lokio/ByteString;", "base64", &[raw])?.text()?,
        "+//+"
    );
    Ok(())
}

#[test]
fn p256_keys_sign_as_rfc_6979_and_verify() -> Result<()> {
    use p256::pkcs8::EncodePrivateKey;
    fn hex(text: &str) -> Vec<u8> {
        let digit = |i| u8::from_str_radix(&text[i..i + 2], 16).unwrap();
        (0..text.len()).step_by(2).map(digit).collect()
    }
    fn read(vm: &Vm<'_>, v: &V) -> Vec<u8> {
        let items = &vm.get(v).unwrap().items;
        items.iter().map(|b| b.num().unwrap() as u8).collect()
    }
    fn array(vm: &mut Vm<'_>, bytes: &[u8]) -> V {
        let items = bytes.iter().map(|b| N(*b as i8 as i64)).collect();
        vm.collection("[B", items).unwrap()
    }
    const FACTORY: &str = "Ljava/security/KeyFactory;";
    const SIGNATURE: &str = "Ljava/security/Signature;";
    const KEY: &str = "Ljava/security/Key;";
    let mut vm = blank();
    vm.bytes = 65536;

    // RFC 6979 A.2.5: the P-256 key, and its SHA-256 signature of "sample".
    let secret = hex("C9AFA9D845BA75166B5C215767B1D6934E50C3DB36E89B127B8A622B120F6721");
    let der = p256::SecretKey::from_slice(&secret).unwrap();
    let der = der.to_pkcs8_der().unwrap();
    let spec = array(&mut vm, der.as_bytes());
    vm.edit(&spec)?.class = "Ljava/security/spec/PKCS8EncodedKeySpec;".into();
    let factory = invoke(&mut vm, FACTORY, "getInstance", &[S("EC".into())])?;
    let private = invoke(
        &mut vm,
        FACTORY,
        "generatePrivate",
        &[factory.clone(), spec],
    )?;
    let signer = invoke(
        &mut vm,
        SIGNATURE,
        "getInstance",
        &[S("SHA256withECDSA".into())],
    )?;
    let sample = array(&mut vm, b"sample");
    invoke(
        &mut vm,
        SIGNATURE,
        "initSign",
        &[signer.clone(), private.clone()],
    )?;
    invoke(
        &mut vm,
        SIGNATURE,
        "update",
        &[signer.clone(), sample.clone()],
    )?;
    let signed = invoke(&mut vm, SIGNATURE, "sign", &[signer.clone()])?;
    let expected = p256::ecdsa::Signature::from_slice(&hex(concat!(
        "EFD48B2AACB6A8FD1140DD9CD45E81D69D2C877B56AAF991C34D0EA84EAF3716",
        "F7CB1C942D657C41D436C7A1B6E29F65F3E900DBB9AFF4064DC4AB2F843ACDA8"
    )))
    .unwrap();
    assert_eq!(read(&vm, &signed), expected.to_der().as_bytes());
    let encoded = invoke(&mut vm, KEY, "getEncoded", &[private])?;
    assert_eq!(read(&vm, &encoded), der.as_bytes());

    // A generated pair: the public half verifies, and survives its encoding.
    const GENERATOR: &str = "Ljava/security/KeyPairGenerator;";
    let generator = invoke(&mut vm, GENERATOR, "getInstance", &[S("EC".into())])?;
    let curve = vm.object(
        "Ljava/security/spec/ECGenParameterSpec;",
        "name",
        S("secp256r1".into()),
    )?;
    invoke(
        &mut vm,
        GENERATOR,
        "initialize",
        &[generator.clone(), curve.clone()],
    )?;
    let pair = invoke(&mut vm, GENERATOR, "generateKeyPair", &[generator.clone()])?;
    let private = invoke(
        &mut vm,
        "Ljava/security/KeyPair;",
        "getPrivate",
        &[pair.clone()],
    )?;
    let public = invoke(&mut vm, "Ljava/security/KeyPair;", "getPublic", &[pair])?;
    invoke(&mut vm, SIGNATURE, "initSign", &[signer.clone(), private])?;
    invoke(
        &mut vm,
        SIGNATURE,
        "update",
        &[signer.clone(), sample.clone()],
    )?;
    let signed = invoke(&mut vm, SIGNATURE, "sign", &[signer.clone()])?;
    let spec = invoke(&mut vm, KEY, "getEncoded", &[public.clone()])?;
    vm.edit(&spec)?.class = "Ljava/security/spec/X509EncodedKeySpec;".into();
    let restored = invoke(&mut vm, FACTORY, "generatePublic", &[factory, spec])?;
    assert_eq!(read(&vm, &restored), read(&vm, &public));
    let other = array(&mut vm, b"samplf");
    for (message, valid) in [(sample, 1), (other, 0)] {
        invoke(
            &mut vm,
            SIGNATURE,
            "initVerify",
            &[signer.clone(), restored.clone()],
        )?;
        invoke(&mut vm, SIGNATURE, "update", &[signer.clone(), message])?;
        let verdict = invoke(
            &mut vm,
            SIGNATURE,
            "verify",
            &[signer.clone(), signed.clone()],
        )?;
        assert_eq!(verdict, N(valid));
    }

    // The point's coordinates come out as Java prints a positive BigInteger.
    const POINT: &str = "Ljava/security/spec/ECPoint;";
    let w = invoke(
        &mut vm,
        "Ljava/security/interfaces/ECPublicKey;",
        "getW",
        &[public.clone()],
    )?;
    let mut point = vec![4];
    for part in ["getAffineX", "getAffineY"] {
        let n = invoke(&mut vm, POINT, part, &[w.clone()])?;
        let bytes = invoke(&mut vm, "Ljava/math/BigInteger;", "toByteArray", &[n])?;
        let bytes = read(&vm, &bytes);
        assert!(bytes[0] < 0x80 && (bytes.len() < 2 || bytes[0] != 0 || bytes[1] >= 0x80));
        let digits = &bytes[bytes.len().saturating_sub(32)..];
        point.extend(std::iter::repeat_n(0, 32 - digits.len()).chain(digits.iter().copied()));
    }
    assert_eq!(point, read(&vm, &public));

    // Anything else is refused the way Java refuses it.
    let raised = |e: anyhow::Error| match e.downcast_ref() {
        Some(GuestException::Raised(class, _)) => *class,
        _ => "",
    };
    let rsa = invoke(&mut vm, GENERATOR, "getInstance", &[S("RSA".into())]);
    assert_eq!(
        raised(rsa.unwrap_err()),
        "Ljava/security/NoSuchAlgorithmException;"
    );
    vm.set(&curve, "name", S("secp384r1".into()))?;
    let wide = invoke(&mut vm, GENERATOR, "initialize", &[generator, curve]);
    assert_eq!(
        raised(wide.unwrap_err()),
        "Ljava/security/InvalidAlgorithmParameterException;"
    );
    let wrong = invoke(&mut vm, SIGNATURE, "initSign", &[signer, public]);
    assert_eq!(
        raised(wrong.unwrap_err()),
        "Ljava/security/InvalidKeyException;"
    );
    Ok(())
}

#[test]
fn the_one_thread_is_interrupted_when_its_call_is_cancelled() -> Result<()> {
    let mut vm = blank();
    let thread = invoke(&mut vm, "Ljava/lang/Thread;", "currentThread", &[])?;
    let one = std::slice::from_ref(&thread);
    assert!(invoke(&mut vm, "Ljava/lang/Thread;", "isInterrupted", one)? == N(0));
    invoke(&mut vm, "Ljava/lang/Thread;", "interrupt", one)?;
    vm.cancel.store(true, Ordering::Relaxed);
    assert!(invoke(&mut vm, "Ljava/lang/Thread;", "isInterrupted", one)? == N(1));
    Ok(())
}

#[test]
fn gcm_matches_published_vectors_and_refuses_a_changed_tag() -> Result<()> {
    let mut vm = blank();
    (vm.steps, vm.bytes) = (5000, 1 << 20);
    let hex = |vm: &mut Vm, text: &str| {
        let bytes = text.as_bytes().chunks(2);
        let bytes = bytes.map(|b| u8::from_str_radix(std::str::from_utf8(b).unwrap(), 16).unwrap());
        let bytes = bytes.map(|b| N(b as i8 as i64)).collect();
        vm.collection("[B", bytes)
    };
    let cipher = "Ljavax/crypto/Cipher;";
    let gcm = "Ljavax/crypto/spec/GCMParameterSpec;";
    let run = |vm: &mut Vm, operation, iv: &str, data: &str| -> Result<String> {
        let key = hex(vm, "feffe9928665731c6d6a8f9467308308")?;
        let (iv, data) = (hex(vm, iv)?, hex(vm, data)?);
        let aad = hex(vm, "feedfacedeadbeeffeedfacedeadbeefabaddad2")?;
        let spec = vm.alloc("Ljavax/crypto/spec/SecretKeySpec;")?;
        let args = [spec.clone(), key, S("AES".into())];
        invoke(vm, "Ljavax/crypto/spec/SecretKeySpec;", "<init>", &args)?;
        let start = vm.alloc(gcm)?;
        invoke(vm, gcm, "<init>", &[start.clone(), N(128), iv])?;
        let made = invoke(vm, cipher, "getInstance", &[S("AES/GCM/NoPadding".into())])?;
        let args = [made.clone(), N(operation), spec, start];
        invoke(vm, cipher, "init", &args)?;
        invoke(vm, cipher, "updateAAD", &[made.clone(), aad])?;
        let out = invoke(vm, cipher, "doFinal", &[made, data])?;
        let out = vm.get(&out)?.items.iter();
        Ok(out
            .map(|b| format!("{:02x}", b.num().unwrap() as u8))
            .collect())
    };
    // McGrew and Viega, "The Galois/Counter Mode of Operation", test cases 4 and 6.
    let plain = "d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a721c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b39";
    let short = "cafebabefacedbaddecaf888";
    let sealed = "42831ec2217774244b7221b784d0d49ce3aa212f2c02a4e035c17e2329aca12e21d514b25466931c7d8f6a5aac84aa051ba30b396a0aac973d58e0915bc94fbc3221a5db94fae95ae7121a47";
    let long = "9313225df88406e555909c5aff5269aa6a7a9538534f7da1e4c303d2a318a728c3c0c95156809539fcf0e2429a6b525416aedbf5a0de6a57a637b39b";
    let other = "8ce24998625615b603a033aca13fb894be9112a5c3a211a8ba262a3cca7e2ca701e4a9a4fba43c90ccdcb281d48c7c6fd62875d2aca417034c34aee5619cc5aefffe0bfa462af43c1699d050";
    assert_eq!(run(&mut vm, 1, short, plain)?, sealed);
    assert_eq!(run(&mut vm, 2, short, sealed)?, plain);
    assert_eq!(run(&mut vm, 1, long, plain)?, other);
    assert_eq!(run(&mut vm, 2, long, other)?, plain);
    let changed = sealed.replacen("42", "43", 1);
    let error = run(&mut vm, 2, short, &changed).unwrap_err();
    let thrown = error.downcast_ref::<GuestException>().context("thrown")?;
    assert!(
        matches!(
            thrown,
            GuestException::Raised("Ljavax/crypto/AEADBadTagException;", _)
        ),
        "{error}"
    );
    Ok(())
}

#[test]
fn numbers_hash_round_and_print_as_java_does() -> Result<()> {
    let mut vm = blank();
    let int = "Ljava/lang/Integer;";
    let long = "Ljava/lang/Long;";
    let math = "Ljava/lang/Math;";
    let double = |x: f64| N(x.to_bits() as i64);
    assert_eq!(
        invoke(&mut vm, int, "toHexString", &[N(-1)])?.text()?,
        "ffffffff"
    );
    assert_eq!(
        invoke(&mut vm, long, "toHexString", &[N(255), N(0)])?.text()?,
        "ff"
    );
    assert_eq!(
        invoke(&mut vm, long, "toString", &[N(-255), N(0), N(16)])?.text()?,
        "-ff"
    );
    assert_eq!(
        invoke(&mut vm, long, "hashCode", &[N(1 << 32 | 5), N(0)])?,
        N(4)
    );
    assert_eq!(
        invoke(&mut vm, "Ljava/lang/Boolean;", "hashCode", &[N(1)])?,
        N(1231)
    );
    assert_eq!(
        invoke(&mut vm, math, "round", &[double(-2.5), N(0)])?,
        N(-2)
    );
    assert_eq!(invoke(&mut vm, math, "round", &[double(2.5), N(0)])?, N(3));
    assert_eq!(
        invoke(&mut vm, math, "sqrt", &[double(9.0), N(0)])?,
        double(3.0)
    );
    let max = Member {
        shorty: Some("DDD".into()),
        ..Member::host(math, "max")
    };
    let args = [double(1.5), N(0), double(-3.0), N(0)];
    assert_eq!(vm.host(&max, &args, 0)?, double(1.5));
    let character = "Ljava/lang/Character;";
    assert_eq!(
        invoke(&mut vm, character, "isHighSurrogate", &[N(0xd83d)])?,
        N(1)
    );
    assert_eq!(
        invoke(&mut vm, character, "isLowSurrogate", &[N(0xd83d)])?,
        N(0)
    );
    assert_eq!(
        invoke(&mut vm, character, "isWhitespace", &[N(0xa0)])?,
        N(0)
    );
    assert_eq!(
        invoke(&mut vm, character, "isWhitespace", &[N(0x20)])?,
        N(1)
    );
    let name = vm.collection("[B", b"hello".iter().map(|b| N((*b).into())).collect())?;
    let made = invoke(&mut vm, "Ljava/util/UUID;", "nameUUIDFromBytes", &[name])?;
    let text = invoke(&mut vm, "Ljava/util/UUID;", "toString", &[made])?;
    assert_eq!(text.text()?, "5d41402a-bc4b-3a76-b971-9d911017c592");
    Ok(())
}

#[test]
fn text_arrays_maps_and_references_answer_their_small_calls() -> Result<()> {
    let mut vm = blank();
    let text = "Lkotlin/text/StringsKt;";
    assert_eq!(
        invoke(&mut vm, text, "last", &[S("ab".into())])?,
        N('b' as i64)
    );
    assert!(invoke(&mut vm, text, "last", &[S("".into())]).is_err());
    let args = [S("7".into()), N(3), N('0' as i64)];
    assert_eq!(invoke(&mut vm, text, "padEnd", &args)?.text()?, "700");
    let chars = vm.collection("[C", vec![N('o' as i64), N('k' as i64)])?;
    assert_eq!(
        invoke(&mut vm, text, "concatToString", &[chars])?.text()?,
        "ok"
    );

    let arrays = "Ljava/util/Arrays;";
    let one = vm.collection("[I", vec![N(1), N(2), N(3)])?;
    let two = vm.collection("[I", vec![N(1), N(2), N(3)])?;
    let pair = [one.clone(), two.clone()];
    assert_eq!(invoke(&mut vm, arrays, "equals", &pair)?, N(1));
    assert_eq!(
        invoke(&mut vm, arrays, "hashCode", &[one.clone()])?,
        N(30817)
    );
    let target = vm.collection("[I", vec![N(0); 4])?;
    let args = [one, target.clone(), N(1), N(1), N(3)];
    invoke(&mut vm, "Lkotlin/collections/ArraysKt;", "copyInto", &args)?;
    assert_eq!(vm.get(&target)?.items, [N(0), N(2), N(3), N(0)]);
    let order = "Lkotlin/comparisons/ComparisonsKt;";
    let words = [S("a".into()), S("b".into())];
    assert_eq!(invoke(&mut vm, order, "maxOf", &words)?.text()?, "b");

    let map = "Ljava/util/HashMap;";
    let held = vm.alloc(map)?;
    invoke(&mut vm, map, "<init>", &[held.clone()])?;
    let entry = [held.clone(), S("k".into()), S("v".into())];
    invoke(&mut vm, map, "put", &entry)?;
    let has = [held.clone(), S("v".into())];
    assert_eq!(invoke(&mut vm, map, "containsValue", &has)?, N(1));
    let wrong = [held.clone(), S("k".into()), S("x".into())];
    assert_eq!(invoke(&mut vm, map, "remove", &wrong)?, N(0));
    assert_eq!(invoke(&mut vm, map, "remove", &entry)?, N(1));
    assert_eq!(invoke(&mut vm, map, "size", &[held])?, N(0));

    let list = "Ljava/util/concurrent/CopyOnWriteArrayList;";
    let copied = vm.alloc(list)?;
    invoke(&mut vm, list, "<init>", &[copied.clone()])?;
    invoke(&mut vm, list, "add", &[copied.clone(), S("x".into())])?;
    assert_eq!(invoke(&mut vm, list, "size", &[copied])?, N(1));

    let weak = "Ljava/lang/ref/WeakReference;";
    let reference = vm.alloc(weak)?;
    invoke(
        &mut vm,
        weak,
        "<init>",
        &[reference.clone(), S("kept".into())],
    )?;
    assert_eq!(invoke(&mut vm, weak, "get", &[reference])?.text()?, "kept");
    Ok(())
}

#[test]
fn work_that_failed_throws_when_its_result_is_asked_for() -> Result<()> {
    let mut vm = blank();
    let future = "Ljava/util/concurrent/Future;";
    let cause = vm.alloc("Ljava/io/IOException;")?;
    let failed = vm.object(future, "failure", cause.clone())?;
    assert_eq!(invoke(&mut vm, future, "isDone", &[failed.clone()])?, N(1));
    let error = invoke(&mut vm, future, "get", &[failed]).unwrap_err();
    let thrown = vm.caught(error)?;
    assert_eq!(
        &*vm.get(&thrown)?.class,
        "Ljava/util/concurrent/ExecutionException;"
    );
    assert_eq!(vm.get(&thrown)?.fields["cause"], cause);
    let thread = "Ljava/lang/Thread;";
    let idle = vm.alloc(thread)?;
    invoke(&mut vm, thread, "<init>", &[idle.clone()])?;
    invoke(&mut vm, thread, "start", &[idle.clone()])?;
    invoke(&mut vm, thread, "join", &[idle])?;
    let wait = [N(0), N(0), N(0)];
    let unit = invoke(&mut vm, "Lkotlinx/coroutines/DelayKt;", "delay", &wait)?;
    assert_eq!(&*vm.get(&unit)?.class, "Lkotlin/Unit;");
    Ok(())
}

#[test]
fn copies_owners_cookies_and_array_text_follow_the_libraries() -> Result<()> {
    let mut vm = blank();
    (vm.steps, vm.bytes) = (20_000, 1 << 20);
    let element = "Lorg/jsoup/nodes/Element;";
    let page = "Lorg/jsoup/nodes/Document;";
    let html = "<div id=x>keep<i>ad</i></div>";
    let doc = invoke(&mut vm, "Lorg/jsoup/Jsoup;", "parse", &[S(html.into())])?;
    let args = [doc.clone(), S("#x".into())];
    let found = invoke(&mut vm, page, "selectFirst", &args)?;
    let owner = invoke(&mut vm, element, "ownerDocument", &[found.clone()])?;
    assert_eq!(owner, doc);
    let copy = invoke(&mut vm, element, "clone", &[found.clone()])?;
    let ads = invoke(&mut vm, element, "select", &[copy.clone(), S("i".into())])?;
    invoke(&mut vm, "Lorg/jsoup/select/Elements;", "remove", &[ads])?;
    assert_eq!(invoke(&mut vm, element, "text", &[copy])?.text()?, "keep");
    assert_eq!(
        invoke(&mut vm, element, "text", &[found])?.text()?,
        "keepad"
    );
    let whole = invoke(&mut vm, page, "outerHtml", &[doc.clone()])?;
    assert_eq!(whole, invoke(&mut vm, page, "html", &[doc])?);
    let plain = [S("a &amp; b".into())];
    let text = invoke(&mut vm, "Lorg/jsoup/nodes/Entities;", "unescape", &plain)?;
    assert_eq!(text.text()?, "a & b");
    // Jsoup parts words at a block, a line break or white space, never between inline tags.
    let html = "<p>Ch.<b>12</b> <i>new</i><br>up</p><div>a</div>b<span>c</span><pre> k  l </pre>";
    let doc = invoke(&mut vm, "Lorg/jsoup/Jsoup;", "parse", &[S(html.into())])?;
    let body = invoke(&mut vm, page, "body", &[doc])?;
    let said = invoke(&mut vm, element, "text", &[body])?;
    assert_eq!(said.text()?, "Ch.12 new up a bc  k  l");

    let cookie = "Lokhttp3/Cookie;";
    let line = S("sid = abc; Path=/; HttpOnly".into());
    let made = invoke(
        &mut vm,
        "Lokhttp3/Cookie$Companion;",
        "parse",
        &[N(0), N(0), line],
    )?;
    assert_eq!(
        invoke(&mut vm, cookie, "name", &[made.clone()])?.text()?,
        "sid"
    );
    assert_eq!(invoke(&mut vm, cookie, "value", &[made])?.text()?, "abc");
    let none = [N(0), N(0), S("no pair".into())];
    assert_eq!(
        invoke(&mut vm, "Lokhttp3/Cookie$Companion;", "parse", &none)?,
        N(0)
    );

    let builder = "Lokhttp3/Response$Builder;";
    let made = vm.alloc(builder)?;
    invoke(&mut vm, builder, "<init>", &[made.clone()])?;
    let args = [made.clone(), S("X-A".into()), S("1".into())];
    invoke(&mut vm, builder, "header", &args)?;
    invoke(
        &mut vm,
        builder,
        "removeHeader",
        &[made.clone(), S("x-a".into())],
    )?;
    let headers = vm.field(&made, "headers", "headers")?.clone();
    assert!(vm.get(&headers)?.fields.is_empty());

    let numbers = vm.collection("[I", vec![N(1), N(-2)])?;
    let arrays = "Ljava/util/Arrays;";
    assert_eq!(
        invoke(&mut vm, arrays, "toString", &[numbers])?.text()?,
        "[1, -2]"
    );
    let words = vm.collection("[Ljava/lang/String;", vec![S("a".into()), N(0)])?;
    assert_eq!(
        invoke(&mut vm, arrays, "toString", &[words])?.text()?,
        "[a, null]"
    );
    let decoded = invoke(
        &mut vm,
        "Landroid/net/Uri;",
        "decode",
        &[S("a%20b+c".into())],
    )?;
    assert_eq!(decoded.text()?, "a b+c");
    Ok(())
}

#[test]
fn a_package_keeps_files_of_its_own_and_none_outside() -> Result<()> {
    let mut vm = blank();
    (vm.steps, vm.bytes) = (5000, 4 << 20);
    let file = "Ljava/io/File;";
    let context = vm.alloc("Landroid/content/Context;")?;
    let dir = invoke(
        &mut vm,
        "Landroid/content/Context;",
        "getCacheDir",
        &[context],
    )?;
    let resolve = |vm: &mut Vm, name: &str| {
        let args = [dir.clone(), S(name.into())];
        invoke(vm, "Lkotlin/io/FilesKt;", "resolve", &args)
    };
    assert!(resolve(&mut vm, "../other").is_err());
    let kept = resolve(&mut vm, "filters.json.zst")?;
    assert_eq!(invoke(&mut vm, file, "exists", &[kept.clone()])?, N(0));
    assert!(invoke(&mut vm, "Lokio/Okio;", "source", &[kept.clone()]).is_err());
    let args = [S("filters".into()), S(".tmp".into()), dir.clone()];
    let temp = invoke(&mut vm, file, "createTempFile", &args)?;
    let args = [temp.clone(), N(0), N(1), N(0)];
    let sink = invoke(&mut vm, "Lokio/Okio;", "sink$default", &args)?;
    let zstd = "Lcom/squareup/zstd/okio/OkioZstd;";
    let sink = invoke(&mut vm, zstd, "zstdCompress", &[sink])?;
    let sink = invoke(&mut vm, "Lokio/Okio;", "buffer", &[sink])?;
    let path = vm.field(&sink, "file", "sink")?.text()?.to_owned();
    vm.write_file(&path, "[1]".into())?;
    let moved = [temp.clone(), kept.clone()];
    assert_eq!(invoke(&mut vm, file, "renameTo", &moved)?, N(1));
    assert_eq!(invoke(&mut vm, file, "delete", &[temp])?, N(0));
    assert_eq!(invoke(&mut vm, file, "exists", &[kept.clone()])?, N(1));
    assert!(invoke(&mut vm, file, "lastModified", &[kept.clone()])?.num()? > 0);
    let source = invoke(&mut vm, "Lokio/Okio;", "source", &[kept.clone()])?;
    let source = invoke(&mut vm, zstd, "zstdDecompress", &[source])?;
    assert_eq!(
        invoke(&mut vm, "Lokio/Okio;", "buffer", &[source])?.text()?,
        "[1]"
    );
    let error = vm
        .write_file("cache/big", "x".repeat(crate::FILES_LIMIT))
        .unwrap_err();
    assert!(error.downcast_ref::<GuestException>().is_some(), "{error}");
    assert_eq!(vm.files.len(), 1);
    assert_eq!(invoke(&mut vm, file, "delete", &[kept])?, N(1));
    Ok(())
}

#[test]
fn an_answer_stays_bytes_until_it_is_read_as_text() -> Result<()> {
    type Sent = Vec<(String, Vec<u8>)>;
    struct Web(std::cell::RefCell<Sent>);
    impl crate::Host for Web {
        fn get(
            &self,
            url: &url::Url,
            _: &crate::Headers,
            _: &AtomicBool,
        ) -> Result<crate::Response> {
            let (kind, body): (&str, &[u8]) = match url.path() {
                "/named" => ("text/html; Charset=euc-kr", &[0xc7, 0xd1, 0xb1, 0xdb]),
                "/cp949" => ("text/html; charset=CP949", &[0x8c, 0x63]),
                "/marked" => ("application/json", b"\xef\xbb\xbf[1]"),
                "/wide" => ("text/plain", &[0xff, 0xfe, b'a', 0]),
                "/broken" => ("text/html", &[0xc7, b'a']),
                "/page" => ("text/html", b"<meta charset=euc-kr><p>\xc7\xd1</p>"),
                _ => ("application/octet-stream", &[0, 0xff, 0x80]),
            };
            Ok(crate::Response {
                status: 200,
                headers: [("content-type".into(), kind.into())].into(),
                body: body.into(),
            })
        }
        fn send(
            &self,
            verb: &str,
            _: &url::Url,
            _: &crate::Headers,
            kind: &str,
            body: &[u8],
            _: &AtomicBool,
        ) -> Result<crate::Response> {
            let kind = format!("{verb} {kind}");
            self.0.borrow_mut().push((kind, body.into()));
            Ok(crate::Response {
                status: 200,
                headers: Default::default(),
                body: vec![],
            })
        }
    }
    let web = Web(Default::default());
    let mut vm = blank();
    vm.bytes = 1 << 20;
    vm.host = Some(&web);
    let call = vm.alloc("Lokhttp3/Call;")?;
    let ask = |vm: &mut Vm, path: &str, post: Option<V>| {
        let link = S(format!("https://a.test/{path}").into());
        let request = vm.object("Lokhttp3/Request;", "url", link)?;
        if let Some(body) = post {
            vm.set(&request, "post", body)?;
        }
        vm.set(&call, "request", request)?;
        let answer = vm.exchange(&call, false)?;
        invoke(vm, "Lokhttp3/Response;", "body", &[answer])
    };
    for (path, text) in [
        ("named", "한글"),
        ("cp949", "똠"),
        ("marked", "[1]"),
        ("wide", "a"),
        ("broken", "\u{fffd}a"),
    ] {
        let body = ask(&mut vm, path, None)?;
        let read = invoke(&mut vm, "Lokhttp3/ResponseBody;", "string", &[body.clone()])?;
        assert_eq!(read.text()?, text, "{path}");
        let again = invoke(&mut vm, "Lokhttp3/ResponseBody;", "string", &[body])?;
        assert_eq!(again, read);
    }
    let body = ask(&mut vm, "raw", None)?;
    let source = invoke(&mut vm, "Lokhttp3/ResponseBody;", "source", &[body.clone()])?;
    assert_eq!(vm.unread(&source)?, [0, 0xff, 0x80]);
    assert_eq!(&**vm.body_bytes(&body, 0)?, [0, 0xff, 0x80]);
    assert_eq!(vm.body_held(&body)?, Some(&[0, 0xff, 0x80][..]));
    vm.read_all(&source, 0)?;
    assert_eq!(vm.body_held(&body)?, None);
    let body = ask(&mut vm, "page", None)?;
    let stream = invoke(&mut vm, "Lokhttp3/ResponseBody;", "byteStream", &[body])?;
    let args = [stream, N(0), S("https://a.test/".into())];
    let page = invoke(&mut vm, "Lorg/jsoup/Jsoup;", "parse", &args)?;
    let found = invoke(&mut vm, "Lorg/jsoup/nodes/Document;", "text", &[page])?;
    assert_eq!(found.text()?, "한");

    let post = |vm: &mut Vm, bytes: &[u8], kind: Option<&str>| {
        let data = vm.byte_array("[B", bytes)?;
        let media = match kind {
            Some(kind) => vm.object("Lokhttp3/MediaType;", "value", S(kind.into()))?,
            None => N(0),
        };
        let class = "Lokhttp3/RequestBody$Companion;";
        let args = [N(0), data, media, N(0), N(0), N(6), N(0)];
        let body = invoke(vm, class, "create$default", &args)?;
        ask(vm, "post", Some(body))
    };
    post(&mut vm, b"q=a", Some("application/x-www-form-urlencoded"))?;
    post(
        &mut vm,
        b"{\"a\":1}",
        Some("application/json; charset=utf-8"),
    )?;
    post(&mut vm, b"1", Some("application/protobuf"))?;
    post(&mut vm, b"\n\x03abc", Some("application/protobuf"))?;
    post(&mut vm, &[8, 0x96, 1], None)?;
    const BUILDER: &str = "Lokhttp3/Request$Builder;";
    let builder = vm.alloc(BUILDER)?;
    let link = S("https://a.test/put".into());
    invoke(&mut vm, BUILDER, "url", &[builder.clone(), link])?;
    let data = vm.byte_array("[B", &[7])?;
    let args = [N(0), data, N(0), N(0), N(0), N(6), N(0)];
    let body = invoke(
        &mut vm,
        "Lokhttp3/RequestBody$Companion;",
        "create$default",
        &args,
    )?;
    let named = [builder.clone(), S("PUT".into()), body];
    invoke(&mut vm, BUILDER, "method", &named)?;
    let request = invoke(&mut vm, BUILDER, "build", &[builder])?;
    let verb = invoke(&mut vm, "Lokhttp3/Request;", "method", &[request.clone()])?;
    assert_eq!(verb.text()?, "PUT");
    vm.set(&call, "request", request)?;
    vm.exchange(&call, false)?;
    let sent = web.0.borrow();
    let sent: Vec<_> = sent
        .iter()
        .map(|(kind, body)| (&**kind, &body[..]))
        .collect();
    assert_eq!(
        sent,
        [
            ("POST application/x-www-form-urlencoded", &b"q=a"[..]),
            ("POST application/json", b"{\"a\":1}"),
            ("POST application/protobuf", b"1"),
            ("POST application/protobuf", b"\n\x03abc"),
            ("POST ", &[8, 0x96, 1]),
            ("PUT ", &[7]),
        ]
    );
    Ok(())
}

#[test]
fn bytes_are_read_and_written_as_okio_and_java_streams_do() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 20;
    let made = |vm: &mut Vm, class: &str, rest: &[V]| -> Result<V> {
        let out = vm.alloc(class)?;
        let args = [&[out.clone()], rest].concat();
        invoke(vm, class, "<init>", &args)?;
        Ok(out)
    };
    const BUFFER: &str = "Lokio/Buffer;";
    const SOURCE: &str = "Lokio/BufferedSource;";
    let hashed = vm.stream(BUFFER, b"xabc".to_vec())?;
    vm.advance(&hashed, 1)?;
    let digest = invoke(&mut vm, BUFFER, "sha256", &[hashed.clone()])?;
    let actual = invoke(&mut vm, "Lokio/ByteString;", "hex", &[digest])?;
    assert_eq!(
        actual.text()?,
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    );
    assert_eq!(vm.unread(&hashed)?, b"abc");
    let buffer = made(&mut vm, BUFFER, &[])?;
    invoke(&mut vm, BUFFER, "writeByte", &[buffer.clone(), N(0x1ff)])?;
    invoke(&mut vm, BUFFER, "writeIntLe", &[buffer.clone(), N(-2)])?;
    invoke(&mut vm, BUFFER, "writeShort", &[buffer.clone(), N(0x8001)])?;
    let long = [buffer.clone(), N(1 << 40), N(0)];
    invoke(&mut vm, BUFFER, "writeLongLe", &long)?;
    invoke(
        &mut vm,
        BUFFER,
        "writeUtf8",
        &[buffer.clone(), S("한a".into())],
    )?;
    let array = vm.byte_array("[B", &[1, 2, 3, 4])?;
    let part = [buffer.clone(), array.clone(), N(1), N(2)];
    invoke(&mut vm, BUFFER, "write", &part)?;
    assert_eq!(invoke(&mut vm, BUFFER, "size", &[buffer.clone()])?, N(21));
    let at = [buffer.clone(), N(0), N(0)];
    assert_eq!(invoke(&mut vm, BUFFER, "getByte", &at)?, N(-1));

    let source = made(&mut vm, "Lokio/ForwardingSource;", &[buffer.clone()])?;
    let wants = [source.clone(), N(22), N(0)];
    assert_eq!(invoke(&mut vm, SOURCE, "request", &wants)?, N(0));
    assert_eq!(
        invoke(&mut vm, SOURCE, "readByte", &[source.clone()])?,
        N(-1)
    );
    assert_eq!(
        invoke(&mut vm, SOURCE, "readIntLe", &[source.clone()])?,
        N(-2)
    );
    let short = invoke(&mut vm, SOURCE, "readShort", &[source.clone()])?;
    assert_eq!(short, N(-32767));
    let long = invoke(&mut vm, SOURCE, "readLongLe", &[source.clone()])?;
    assert_eq!(long, N(1 << 40));
    let count = [source.clone(), N(3), N(0)];
    assert_eq!(invoke(&mut vm, SOURCE, "readUtf8", &count)?.text()?, "한");
    invoke(&mut vm, SOURCE, "skip", &[source.clone(), N(1), N(0)])?;
    let left = invoke(&mut vm, SOURCE, "readByteArray", &[source.clone()])?;
    assert_eq!(vm.bytes_of(&left)?, [2, 3]);
    assert_eq!(
        invoke(&mut vm, SOURCE, "exhausted", &[source.clone()])?,
        N(1)
    );
    let early = invoke(&mut vm, SOURCE, "readByte", &[source]).unwrap_err();
    assert!(matches!(
        early.downcast_ref(),
        Some(GuestException::Raised("Ljava/io/EOFException;", _))
    ));

    const INPUT: &str = "Ljava/io/InputStream;";
    let input = made(&mut vm, "Ljava/io/ByteArrayInputStream;", &[array.clone()])?;
    assert_eq!(invoke(&mut vm, INPUT, "read", &[input.clone()])?, N(1));
    let into = vm.byte_array("[B", &[0; 8])?;
    let read = invoke(&mut vm, INPUT, "read", &[input.clone(), into.clone()])?;
    assert_eq!((read, &vm.bytes_of(&into)?[..4]), (N(3), &[2, 3, 4, 0][..]));
    assert_eq!(
        invoke(&mut vm, INPUT, "read", &[input.clone(), into])?,
        N(-1)
    );
    assert_eq!(invoke(&mut vm, INPUT, "read", &[input])?, N(-1));

    const OUTPUT: &str = "Ljava/io/ByteArrayOutputStream;";
    let output = made(&mut vm, OUTPUT, &[])?;
    invoke(&mut vm, OUTPUT, "write", &[output.clone(), N(0x80)])?;
    invoke(&mut vm, OUTPUT, "write", &[output.clone(), array])?;
    let kept = invoke(&mut vm, OUTPUT, "toByteArray", &[output.clone()])?;
    assert_eq!(vm.bytes_of(&kept)?, [0x80, 1, 2, 3, 4]);
    let all = made(&mut vm, BUFFER, &[])?;
    let moved = invoke(&mut vm, BUFFER, "writeAll", &[all.clone(), output])?;
    let bytes = invoke(&mut vm, "Lkotlin/io/ByteStreamsKt;", "readBytes", &[all])?;
    assert_eq!(
        (moved, vm.bytes_of(&bytes)?),
        (N(5), vec![0x80, 1, 2, 3, 4])
    );

    const CURSOR: &str = "Lokio/Buffer$UnsafeCursor;";
    let long = (0..10000).map(|n| n as u8).collect::<Vec<_>>();
    let seen = vm.stream(BUFFER, long.clone())?;
    invoke(&mut vm, BUFFER, "skip", &[seen.clone(), N(3), N(0)])?;
    let cursor = made(&mut vm, CURSOR, &[])?;
    invoke(
        &mut vm,
        BUFFER,
        "readAndWriteUnsafe",
        &[seen.clone(), cursor.clone()],
    )?;
    let mut spans = vec![invoke(
        &mut vm,
        CURSOR,
        "seek",
        &[cursor.clone(), N(0), N(0)],
    )?];
    while spans.last() != Some(&N(-1)) {
        let window = vm
            .field(&cursor, "Lokio/Buffer$UnsafeCursor;:data", "window")?
            .clone();
        vm.edit(&window)?
            .items
            .iter_mut()
            .for_each(|byte| *byte = N(byte.num().unwrap() ^ 1));
        spans.push(invoke(&mut vm, CURSOR, "next", &[cursor.clone()])?);
    }
    invoke(
        &mut vm,
        "Lkotlin/io/CloseableKt;",
        "closeFinally",
        &[cursor, N(0)],
    )?;
    assert_eq!(spans, [N(8192), N(1805), N(-1)]);
    let changed = long[3..].iter().map(|byte| byte ^ 1).collect::<Vec<_>>();
    assert_eq!(vm.read_all(&seen, 0)?, changed);

    vm.bytes = 8 << 20;
    let long = (0..3 << 20).map(|n| n as u8).collect::<Vec<_>>();
    let from = vm.stream(BUFFER, long.clone())?;
    let body = vm.object("Lokhttp3/ResponseBody;", "source", from.clone())?;
    let into = vm.stream(BUFFER, vec![])?;
    while vm.pull(&from, &into, 8192, 0)? > 0 {
        let held = match vm.get(&from)?.fields.get(":data") {
            Some(B(held)) => held.len(),
            _ => 0,
        };
        assert!(vm.body_held(&body)?.is_none());
        assert!(held <= vm.unread(&from)?.len() + (1 << 20) + 8192);
    }
    assert!(vm.read_all(&into, 0)? == long);

    let held = vm.stream(BUFFER, vec![0xff, 0])?;
    let body = vm.object("Lokhttp3/ResponseBody;", "source", held)?;
    let bytes = invoke(&mut vm, "Lokhttp3/ResponseBody;", "bytes", &[body])?;
    assert_eq!(vm.get(&bytes)?.items, [N(-1), N(0)]);
    Ok(())
}

#[test]
fn platform_serializers_describe_themselves_to_a_format_a_package_brings() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 20;
    const DESCRIPTOR: &str = "Lkotlinx/serialization/descriptors/SerialDescriptor;";
    const KINDS: &str = "Lkotlinx/serialization/descriptors/";
    const BUILTIN: &str = "Lkotlinx/serialization/builtins/BuiltinSerializersKt;";
    let text = vm.constant(
        "Lkotlinx/serialization/internal/StringSerializer;",
        "INSTANCE",
    )?;
    let list = invoke(&mut vm, BUILTIN, "ListSerializer", &[text])?;
    let strategy = "Lkotlinx/serialization/KSerializer;";
    let described = invoke(&mut vm, strategy, "getDescriptor", &[list.clone()])?;
    let again = invoke(&mut vm, strategy, "getDescriptor", &[list])?;
    assert_eq!(described, again);
    let kind = invoke(&mut vm, DESCRIPTOR, "getKind", &[described.clone()])?;
    assert_eq!(
        kind,
        vm.constant(&format!("{KINDS}StructureKind$LIST;"), "INSTANCE")?
    );
    let count = invoke(
        &mut vm,
        DESCRIPTOR,
        "getElementsCount",
        &[described.clone()],
    )?;
    let notes = [described.clone(), N(0)];
    let notes = invoke(&mut vm, DESCRIPTOR, "getElementAnnotations", &notes)?;
    assert_eq!((count, vm.get(&notes)?.items.len()), (N(1), 0));
    let inner = invoke(
        &mut vm,
        DESCRIPTOR,
        "getElementDescriptor",
        &[described, N(0)],
    )?;
    let kind = invoke(&mut vm, DESCRIPTOR, "getKind", &[inner.clone()])?;
    assert_eq!(
        &*vm.get(&kind)?.class,
        "Lkotlinx/serialization/descriptors/PrimitiveKind$STRING;"
    );
    assert!(vm
        .dex
        .derives(&vm.get(&kind)?.class, &format!("{KINDS}PrimitiveKind;")));
    assert!(!vm
        .dex
        .derives(&vm.get(&kind)?.class, &format!("{KINDS}StructureKind;")));
    let name = invoke(&mut vm, DESCRIPTOR, "getSerialName", &[inner])?;
    assert_eq!(name.text()?, "kotlin.String");
    let bytes = invoke(&mut vm, BUILTIN, "ByteArraySerializer", &[])?;
    assert_eq!(bytes, invoke(&mut vm, BUILTIN, "ByteArraySerializer", &[])?);

    const INTEGERS: &str = "Lkotlinx/serialization/protobuf/ProtoIntegerType;";
    let all = invoke(&mut vm, INTEGERS, "values", &[])?;
    let fixed = vm.get(&all)?.items[2].clone();
    assert_eq!(fixed, vm.constant(INTEGERS, "FIXED")?);
    assert_eq!(
        invoke(&mut vm, "Ljava/lang/Enum;", "ordinal", &[fixed])?,
        N(2)
    );

    // "hi" as a raw deflate stream.
    let packed = vm.stream("Lokio/Buffer;", vec![0xcb, 0xc8, 0x04, 0x00])?;
    let inflater = vm.alloc("Ljava/util/zip/Inflater;")?;
    invoke(
        &mut vm,
        "Ljava/util/zip/Inflater;",
        "<init>",
        &[inflater.clone(), N(1)],
    )?;
    let plain = vm.alloc("Lokio/InflaterSource;")?;
    let args = [plain.clone(), packed, inflater];
    invoke(&mut vm, "Lokio/InflaterSource;", "<init>", &args)?;
    let read = invoke(&mut vm, "Lokio/BufferedSource;", "readUtf8", &[plain])?;
    assert_eq!(read.text()?, "hi");
    Ok(())
}

#[test]
fn a_stepped_range_ends_on_its_last_element() -> Result<()> {
    let mut vm = blank();
    let last = |vm: &mut Vm<'_>, args: &[V]| {
        let class = "Lkotlin/internal/ProgressionUtilKt;";
        invoke(vm, class, "getProgressionLastElement", args)
    };
    for (start, end, step, expected) in [
        (0, 7, 2, 6),
        (0, 8, 2, 8),
        (10, 0, -3, 1),
        (5, 3, 1, 3),
        (3, 5, -1, 5),
        (-7, 8, 5, 8),
    ] {
        assert_eq!(last(&mut vm, &[N(start), N(end), N(step)])?, N(expected));
    }
    let long = |n| [N(n), N(0)];
    let ends = [long(i64::MIN), long(i64::MAX), long(2)].concat();
    assert_eq!(last(&mut vm, &ends)?, N(i64::MAX - 1));
    let back = [long(i64::MAX), long(i64::MIN), long(-2)].concat();
    assert_eq!(last(&mut vm, &back)?, N(i64::MIN + 1));
    let zero = last(&mut vm, &[N(0), N(1), N(0)]).unwrap_err();
    assert!(zero.downcast_ref::<GuestException>().is_some());
    Ok(())
}

#[test]
fn an_item_an_array_may_lack_is_null_or_boxed() -> Result<()> {
    let mut vm = blank();
    vm.steps = 1000;
    vm.bytes = 1 << 16;
    const ARRAYS: &str = "Lkotlin/collections/ArraysKt;";
    let bytes = vm.alloc("[B")?;
    let empty = vm.alloc("[B")?;
    vm.edit(&bytes)?.items = vec![N(7), N(-2)];
    let unbox = |vm: &mut Vm<'_>, boxed: V| invoke(vm, "Ljava/lang/Byte;", "byteValue", &[boxed]);
    for (name, expected) in [("firstOrNull", 7), ("lastOrNull", -2)] {
        let found = invoke(&mut vm, ARRAYS, name, std::slice::from_ref(&bytes))?;
        assert_eq!(&*vm.get(&found)?.class, "Ljava/lang/Byte;");
        assert_eq!(unbox(&mut vm, found)?, N(expected));
        let none = invoke(&mut vm, ARRAYS, name, std::slice::from_ref(&empty))?;
        assert_eq!(none, N(0));
    }
    let second = invoke(&mut vm, ARRAYS, "getOrNull", &[bytes.clone(), N(1)])?;
    assert_eq!(unbox(&mut vm, second)?, N(-2));
    let past = invoke(&mut vm, ARRAYS, "getOrNull", &[bytes.clone(), N(2)])?;
    assert_eq!(past, N(0));
    let several = invoke(
        &mut vm,
        ARRAYS,
        "singleOrNull",
        std::slice::from_ref(&bytes),
    )?;
    assert_eq!(several, N(0));
    // Where the item must be there, a primitive array answers the number itself.
    let last = invoke(&mut vm, ARRAYS, "last", std::slice::from_ref(&bytes))?;
    assert_eq!(last, N(-2));
    assert!(invoke(&mut vm, ARRAYS, "last", std::slice::from_ref(&empty)).is_err());
    let words = vm.alloc("[Ljava/lang/String;")?;
    vm.edit(&words)?.items = vec![S("a".into()), S("b".into())];
    let word = invoke(&mut vm, ARRAYS, "lastOrNull", &[words])?;
    assert_eq!(word.text()?, "b");
    Ok(())
}

#[test]
fn a_setting_row_answers_under_the_plain_row_class() -> Result<()> {
    let mut vm = blank();
    vm.steps = 1000;
    vm.bytes = 1 << 16;
    const ROW: &str = "Landroidx/preference/Preference;";
    const LIST: &str = "Landroidx/preference/ListPreference;";
    let list = vm.alloc(LIST)?;
    invoke(&mut vm, ROW, "setSummary", &[list.clone(), S("now".into())])?;
    invoke(&mut vm, ROW, "setKey", &[list.clone(), S("k".into())])?;
    assert_eq!(
        invoke(&mut vm, LIST, "getSummary", std::slice::from_ref(&list))?.text()?,
        "now"
    );
    assert_eq!(
        invoke(&mut vm, ROW, "getKey", std::slice::from_ref(&list))?.text()?,
        "k"
    );
    assert_eq!(
        invoke(&mut vm, ROW, "getTitle", std::slice::from_ref(&list))?,
        N(0)
    );
    let find = |vm: &mut Vm<'_>, key: &str| {
        invoke(vm, LIST, "findIndexOfValue", &[list.clone(), S(key.into())])
    };
    assert_eq!(find(&mut vm, "b")?, N(-1));
    let keys = vm.alloc("[Ljava/lang/CharSequence;")?;
    vm.edit(&keys)?.items = vec![S("a".into()), S("b".into())];
    invoke(&mut vm, LIST, "setEntryValues", &[list.clone(), keys])?;
    assert_eq!(find(&mut vm, "b")?, N(1));
    assert_eq!(find(&mut vm, "c")?, N(-1));
    let plain = vm.alloc(ROW)?;
    invoke(&mut vm, ROW, "setTitle", &[plain.clone(), S("t".into())])?;
    invoke(
        &mut vm,
        ROW,
        "setOnPreferenceClickListener",
        &[plain.clone(), N(0)],
    )?;
    assert!(invoke(&mut vm, ROW, "setIcon", &[plain.clone(), N(0)]).is_err());
    Ok(())
}

#[test]
fn multipart_form_fields_have_bounded_repeatable_wire_encoding() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    let class = "Lokhttp3/MultipartBody$Builder;";
    let defaults = vm.alloc(class)?;
    invoke(
        &mut vm,
        class,
        "<init>",
        &[defaults.clone(), N(0), N(1), N(0)],
    )?;
    assert_eq!(
        vm.field(&defaults, "boundary", "boundary")?.text()?.len(),
        32
    );
    let b = vm.alloc(class)?;
    invoke(
        &mut vm,
        class,
        "<init>",
        &[b.clone(), S("test-boundary".into())],
    )?;
    assert!(invoke(&mut vm, class, "build", &[b.clone()]).is_err());
    let media = vm.constant("Lokhttp3/MultipartBody;", "FORM")?;
    invoke(&mut vm, class, "setType", &[b.clone(), media])?;
    invoke(
        &mut vm,
        class,
        "addFormDataPart",
        &[b.clone(), S("a\"\r\n".into()), S("hello".into())],
    )?;
    let body = invoke(&mut vm, class, "build", &[b.clone()])?;
    let sink = vm.stream("Lokio/Buffer;", vec![])?;
    invoke(
        &mut vm,
        "Lokhttp3/RequestBody;",
        "writeTo",
        &[body.clone(), sink.clone()],
    )?;
    let expected = b"--test-boundary\r\nContent-Disposition: form-data; name=\"a%22%0D%0A\"\r\nContent-Length: 5\r\n\r\nhello\r\n--test-boundary--\r\n";
    assert_eq!(vm.unread(&sink)?, expected);
    let media = vm.field(&body, "media", "media")?.clone();
    assert_eq!(
        vm.field(&media, "value", "kind")?.text()?,
        "multipart/form-data; boundary=test-boundary"
    );
    assert!(invoke(&mut vm, class, "<init>", &[b, S("bad\r\nboundary".into())]).is_err());
    Ok(())
}

#[test]
fn multipart_binary_parts_keep_bytes_and_reject_reserved_headers() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    let c = "Lokhttp3/MultipartBody$Builder;";
    let b = vm.alloc(c)?;
    invoke(&mut vm, c, "<init>", &[b.clone(), S("boundary".into())])?;
    let bytes = vm.object(
        "Lokhttp3/RequestBody;",
        "bytes",
        B(Arc::new(vec![0, 255, 13, 10])),
    )?;
    invoke(
        &mut vm,
        c,
        "addFormDataPart",
        &[
            b.clone(),
            S("file".into()),
            S("a\".bin".into()),
            bytes.clone(),
        ],
    )?;
    let headers = vm.alloc("Lokhttp3/Headers;")?;
    vm.set_header(&headers, "X-Test", "yes")?;
    let part = invoke(
        &mut vm,
        "Lokhttp3/MultipartBody$Part;",
        "create",
        &[headers.clone(), bytes.clone()],
    )?;
    invoke(&mut vm, c, "addPart", &[b.clone(), part])?;
    vm.set_header(&headers, "Content-Length", "0")?;
    assert!(invoke(&mut vm, c, "addPart", &[b.clone(), headers, bytes]).is_err());
    let body = invoke(&mut vm, c, "build", &[b])?;
    let sink = vm.stream("Lokio/Buffer;", vec![])?;
    invoke(
        &mut vm,
        "Lokhttp3/RequestBody;",
        "writeTo",
        &[body, sink.clone()],
    )?;
    let data = vm.unread(&sink)?;
    assert_eq!(
        data.windows(4).filter(|p| *p == [0, 255, 13, 10]).count(),
        2
    );
    let text = String::from_utf8_lossy(&data);
    assert!(text.contains("filename=\"a%22.bin\""));
    assert!(text.to_lowercase().contains("x-test: yes\r\n"));
    Ok(())
}

#[test]
fn random_multipart_boundaries_do_not_change_part_semantics() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    let mut encoded = vec![];
    for _ in 0..2 {
        let c = "Lokhttp3/MultipartBody$Builder;";
        let b = vm.alloc(c)?;
        invoke(&mut vm, c, "<init>", &[b.clone()])?;
        let boundary = vm.field(&b, "boundary", "boundary")?.text()?.to_owned();
        invoke(
            &mut vm,
            c,
            "addFormDataPart",
            &[b.clone(), S("name".into()), S("value".into())],
        )?;
        let body = invoke(&mut vm, c, "build", &[b])?;
        let sink = vm.stream("Lokio/Buffer;", vec![])?;
        invoke(
            &mut vm,
            "Lokhttp3/RequestBody;",
            "writeTo",
            &[body, sink.clone()],
        )?;
        let wire = String::from_utf8(vm.unread(&sink)?.to_vec())?;
        assert!(wire.starts_with(&format!("--{boundary}\r\n")));
        assert!(wire.ends_with(&format!("--{boundary}--\r\n")));
        encoded.push(wire.replace(&format!("--{boundary}"), "--BOUNDARY"));
    }
    assert_eq!(encoded[0], encoded[1]);
    Ok(())
}

#[test]
fn virtual_sockets_exchange_binary_and_close_without_host_ports() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    let server = vm.alloc("Ljava/net/ServerSocket;")?;
    invoke(
        &mut vm,
        "Ljava/net/ServerSocket;",
        "<init>",
        &[server.clone(), N(0)],
    )?;
    let port = invoke(
        &mut vm,
        "Ljava/net/ServerSocket;",
        "getLocalPort",
        &[server.clone()],
    )?;
    assert!(invoke(
        &mut vm,
        "Ljava/net/ServerSocket;",
        "accept",
        &[server.clone()]
    )
    .unwrap_err()
    .to_string()
    .contains("would block"));
    let socket = vm.alloc("Ljava/net/Socket;")?;
    assert!(invoke(
        &mut vm,
        "Ljava/net/Socket;",
        "<init>",
        &[socket.clone(), S("example.org".into()), port.clone()]
    )
    .is_err());
    invoke(
        &mut vm,
        "Ljava/net/Socket;",
        "<init>",
        &[socket.clone(), S("localhost".into()), port],
    )?;
    let peer = invoke(
        &mut vm,
        "Ljava/net/ServerSocket;",
        "accept",
        &[server.clone()],
    )?;
    let output = invoke(
        &mut vm,
        "Ljava/net/Socket;",
        "getOutputStream",
        &[socket.clone()],
    )?;
    let input = invoke(
        &mut vm,
        "Ljava/net/Socket;",
        "getInputStream",
        &[peer.clone()],
    )?;
    assert!(invoke(&mut vm, "Ljava/io/InputStream;", "read", &[input.clone()]).is_err());
    assert!(vm.read_all(&input, 0).is_err());
    let empty = vm.byte_array("[B", &[])?;
    assert_eq!(
        invoke(
            &mut vm,
            "Ljava/io/InputStream;",
            "read",
            &[input.clone(), empty]
        )?,
        N(0)
    );
    let bytes = vm.byte_array("[B", &[0, 255, 128])?;
    invoke(
        &mut vm,
        "Ljava/io/OutputStream;",
        "write",
        &[output.clone(), bytes],
    )?;
    for byte in [0, 255, 128] {
        assert_eq!(
            invoke(&mut vm, "Ljava/io/InputStream;", "read", &[input.clone()])?,
            N(byte)
        );
    }
    invoke(
        &mut vm,
        "Ljava/io/OutputStream;",
        "close",
        &[output.clone()],
    )?;
    assert_eq!(
        invoke(&mut vm, "Ljava/io/InputStream;", "read", &[input])?,
        N(-1)
    );
    assert!(invoke(&mut vm, "Ljava/io/OutputStream;", "write", &[output, N(1)]).is_err());
    invoke(&mut vm, "Ljava/net/ServerSocket;", "close", &[server])?;
    assert!(!vm.cache.keys().any(|k| k.starts_with(":socket:")));
    Ok(())
}

#[test]
fn virtual_socket_limits_and_cancellation_leave_buffers_unchanged() -> Result<()> {
    let cancel = AtomicBool::new(false);
    let dex = Program::default();
    let mut vm = fixture(&dex, &cancel);
    vm.bytes = 8 << 20;
    vm.steps = 10000;
    let server = vm.alloc("Ljava/net/ServerSocket;")?;
    invoke(
        &mut vm,
        "Ljava/net/ServerSocket;",
        "<init>",
        &[server.clone(), N(1234)],
    )?;
    let socket = vm.alloc("Ljava/net/Socket;")?;
    invoke(
        &mut vm,
        "Ljava/net/Socket;",
        "<init>",
        &[socket.clone(), S("127.0.0.1".into()), N(1234)],
    )?;
    let output = invoke(&mut vm, "Ljava/net/Socket;", "getOutputStream", &[socket])?;
    let bytes = vm.byte_array("[B", &vec![42; 65536])?;
    invoke(
        &mut vm,
        "Ljava/io/OutputStream;",
        "write",
        &[output.clone(), bytes],
    )?;
    assert!(invoke(
        &mut vm,
        "Ljava/io/OutputStream;",
        "write",
        &[output.clone(), N(1)]
    )
    .is_err());
    let pipe = vm.field(&output, ":pipe", "pipe")?.clone();
    assert_eq!(vm.unread(&pipe)?.len(), 65536);
    cancel.store(true, Ordering::Relaxed);
    assert!(invoke(&mut vm, "Ljava/io/OutputStream;", "write", &[output, N(1)]).is_err());
    assert_eq!(vm.unread(&pipe)?.len(), 65536);
    invoke(
        &mut vm,
        "Ljava/net/ServerSocket;",
        "close",
        &[server.clone()],
    )?;
    assert!(vm.get(&server)?.items.is_empty());
    assert!(!vm.cache.keys().any(|k| k.starts_with(":socket:")));
    Ok(())
}

#[test]
fn cached_dom_and_browser_handles_move_and_release_on_the_next_thread() -> Result<()> {
    let cancel = AtomicBool::new(false);
    let program = Program::default();
    let mut vm = fixture(&program, &cancel);
    let doc = invoke(
        &mut vm,
        "Lorg/jsoup/Jsoup;",
        "parse",
        &[S("<p>first</p><p>second</p>".into())],
    )?;
    let node = invoke(
        &mut vm,
        "Lorg/jsoup/nodes/Document;",
        "selectFirst",
        &[doc.clone(), S("p + p".into())],
    )?;
    let weak = std::sync::Arc::downgrade(&vm.get(&node)?.dom.as_ref().unwrap().document);
    let (_, closed) = browser_fixture(&mut vm, vec![])?;
    let heap = std::mem::take(&mut vm.heap);
    std::thread::spawn(move || -> Result<()> {
        let cancel = AtomicBool::new(false);
        let program = Program::default();
        let mut vm = fixture(&program, &cancel);
        vm.heap = heap;
        invoke(
            &mut vm,
            "Lorg/jsoup/nodes/Element;",
            "addClass",
            &[node.clone(), S("moved".into())],
        )?;
        let found = invoke(
            &mut vm,
            "Lorg/jsoup/nodes/Document;",
            "selectFirst",
            &[doc, S(".moved".into())],
        )?;
        assert_eq!(found, node);
        assert_eq!(
            invoke(&mut vm, "Lorg/jsoup/nodes/Element;", "text", &[found])?,
            S("second".into())
        );
        Ok(())
    })
    .join()
    .unwrap()?;
    assert!(weak.upgrade().is_none());
    assert_eq!(closed.load(Ordering::Relaxed), 1);
    Ok(())
}

struct TestBrowser {
    events: std::collections::VecDeque<crate::BrowserEvent>,
    closed: std::sync::Arc<std::sync::atomic::AtomicUsize>,
}
impl crate::Browser for TestBrowser {
    fn exchange(
        &mut self,
        _: crate::BrowserCommand,
        _: &AtomicBool,
        _: std::time::Instant,
    ) -> Result<crate::BrowserEvent> {
        Ok(self.events.pop_front().unwrap_or(crate::BrowserEvent::Idle))
    }
    fn close(&mut self) {
        self.closed.fetch_add(1, Ordering::Relaxed);
    }
}
fn browser_fixture(
    vm: &mut Vm<'_>,
    events: Vec<crate::BrowserEvent>,
) -> Result<(V, std::sync::Arc<std::sync::atomic::AtomicUsize>)> {
    let view = vm.alloc("Landroid/webkit/WebView;")?;
    let settings = vm.alloc("Landroid/webkit/WebSettings;")?;
    vm.set(&view, ":settings", settings)?;
    let closed = std::sync::Arc::new(std::sync::atomic::AtomicUsize::new(0));
    vm.edit(&view)?.browser = Some(std::sync::Arc::new(std::sync::Mutex::new(
        crate::browser::BrowserSession {
            driver: Some(Box::new(TestBrowser {
                events: events.into(),
                closed: closed.clone(),
            })),
            deadline: std::time::Instant::now() + std::time::Duration::from_secs(30),
        },
    )));
    Ok((view, closed))
}

#[test]
fn webview_calls_guest_value_callback_and_releases_driver_once() -> Result<()> {
    let (mut unit, mut callback) = guest(2, &[0x015b, 0, 0x000e]);
    unit.data[2] = 2;
    callback.name = "onReceiveValue".into();
    let mut field = Member::host("LTest;", "value");
    field.key = "value".into();
    unit.fields.push(field);
    unit.methods.push(callback);
    unit.bodies
        .insert("LTest;".into(), [("onReceiveValue".into(), vec![0])].into());
    let mut program = Program::default();
    program.units.push(unit);
    program.test_class("LTest;", "Ljava/lang/Object;", 0);
    let cancel = AtomicBool::new(false);
    let mut vm = fixture(&program, &cancel);
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    let callback = vm.alloc("LTest;")?;
    let (view, closed) = browser_fixture(
        &mut vm,
        vec![crate::BrowserEvent::Evaluation {
            id: 1,
            json: "\"value\"".into(),
        }],
    )?;
    invoke(
        &mut vm,
        "Landroid/webkit/WebView;",
        "evaluateJavascript",
        &[view.clone(), S("anything()".into()), callback.clone()],
    )?;
    assert_eq!(
        vm.field(&callback, "value", "callback result")?,
        &S("\"value\"".into())
    );
    assert!(!vm.get(&view)?.fields.contains_key(":evaluation:1"));
    invoke(
        &mut vm,
        "Landroid/webkit/WebView;",
        "destroy",
        &[view.clone()],
    )?;
    invoke(
        &mut vm,
        "Landroid/webkit/WebView;",
        "destroy",
        &[view.clone()],
    )?;
    assert_eq!(closed.load(Ordering::Relaxed), 1);
    assert!(invoke(
        &mut vm,
        "Landroid/webkit/WebView;",
        "evaluateJavascript",
        &[view, S("1".into()), N(0)]
    )
    .is_err());
    drop(vm);
    assert_eq!(closed.load(Ordering::Relaxed), 1);
    Ok(())
}

#[test]
fn webview_rejects_file_requests_and_closes_on_cancel_deadline_or_bad_result() -> Result<()> {
    for case in 0..4 {
        let cancel = AtomicBool::new(false);
        let program = Program::default();
        let mut vm = fixture(&program, &cancel);
        vm.bytes = 1 << 20;
        vm.steps = 10000;
        let event = if case == 0 {
            crate::BrowserEvent::Request {
                id: 1,
                url: "file:///etc/passwd".into(),
                method: "GET".into(),
                headers: Default::default(),
                body: vec![],
                main_frame: true,
            }
        } else {
            crate::BrowserEvent::Evaluation {
                id: 1,
                json: "not JSON".into(),
            }
        };
        let (view, closed) = browser_fixture(&mut vm, vec![event])?;
        if case == 1 {
            cancel.store(true, Ordering::Relaxed);
        }
        if case == 2 {
            vm.get(&view)?
                .browser
                .as_ref()
                .unwrap()
                .lock()
                .unwrap()
                .deadline = std::time::Instant::now();
        }
        assert!(invoke(
            &mut vm,
            "Landroid/webkit/WebView;",
            "evaluateJavascript",
            &[view.clone(), S("1".into()), N(0)]
        )
        .is_err());
        assert!(vm.get(&view)?.browser.is_none());
        assert_eq!(closed.load(Ordering::Relaxed), 1);
    }
    let mut vm = blank();
    let (_, closed) = browser_fixture(&mut vm, vec![])?;
    drop(vm);
    assert_eq!(closed.load(Ordering::Relaxed), 1);
    Ok(())
}

#[test]
fn browser_post_preserves_bytes_media_and_engine_cookies() -> Result<()> {
    struct Web;
    impl crate::Host for Web {
        fn cookies(&self, _: &url::Url) -> Option<String> {
            panic!("browser requests must not read application cookies")
        }
        fn get(&self, _: &url::Url, _: &crate::Headers, _: &AtomicBool) -> Result<crate::Response> {
            bail!("unexpected GET")
        }
        fn browser_request(
            &self,
            verb: &str,
            _: &url::Url,
            headers: &crate::Headers,
            body: &[u8],
            _: &AtomicBool,
        ) -> Result<crate::Response> {
            assert_eq!(verb, "POST");
            assert_eq!(
                headers.get("content-type").map(String::as_str),
                Some("application/octet-stream")
            );
            assert_eq!(body, [0, 255]);
            assert_eq!(
                headers.get("Cookie").map(String::as_str),
                Some("session=browser")
            );
            Ok(crate::Response {
                status: 201,
                headers: Default::default(),
                body: b"saved".to_vec(),
            })
        }
    }
    let mut vm = blank();
    vm.host = Some(&Web);
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    let response = vm.browser_fetch(
        "https://example.org/",
        "POST",
        [
            ("content-type".into(), "application/octet-stream".into()),
            ("Cookie".into(), "session=browser".into()),
        ]
        .into(),
        vec![0, 255],
        0,
    )?;
    assert_eq!(response.status, 201);
    assert_eq!(response.body, b"saved");
    assert!(vm
        .browser_fetch("http://127.0.0.1/", "GET", Default::default(), vec![], 0)
        .is_err());
    Ok(())
}

#[test]
fn browser_http_requires_an_explicit_isolated_host() -> Result<()> {
    struct Legacy;
    impl crate::Host for Legacy {
        fn get(&self, _: &url::Url, _: &crate::Headers, _: &AtomicBool) -> Result<crate::Response> {
            panic!("WebView must not fall back to the application HTTP client")
        }
    }
    let mut vm = blank();
    vm.host = Some(&Legacy);
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    for verb in ["GET", "HEAD", "POST"] {
        let error = vm
            .browser_fetch("https://example.org/", verb, Default::default(), vec![], 0)
            .err()
            .expect("isolated HTTP must be unavailable")
            .to_string();
        assert!(
            error.contains("isolated WebView HTTP host unavailable"),
            "{verb}: {error}"
        );
    }
    Ok(())
}

#[test]
fn search_super_dispatch_does_not_reenter_override() -> Result<()> {
    let (mut unit, mut method) = guest(5, &[0x7012, 0x000f]);
    unit.data[2] = 5;
    method.name = "getSearchAnime".into();
    unit.methods.push(method);
    unit.bodies
        .insert("LTest;".into(), [("getSearchAnime".into(), vec![0])].into());
    let mut program = Program::default();
    program.units.push(unit);
    program.test_class("LTest;", crate::dex::ANIME, 0);
    let cancel = AtomicBool::new(false);
    let mut vm = fixture(&program, &cancel);
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    let source = vm.alloc("LTest;")?;
    let args = [N(1), S("query".into()), N(0), N(0)];
    assert_eq!(vm.source_entry(&source, "getSearchAnime", &args)?, N(7));
    let mut input = vec![source];
    input.extend(args);
    let error = invoke(&mut vm, crate::dex::ANIME, "getSearchAnime", &input)
        .unwrap_err()
        .to_string();
    assert!(error.contains("searchAnimeRequest"), "{error}");
    Ok(())
}

#[test]
fn webview_request_uri_and_virtual_viewport_reach_android_dispatch() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    for (text, path) in [
        ("https://example.org/a%20b?q=1", "/a b"),
        ("a/../b", "a/../b"),
        ("//host/path", "/path"),
    ] {
        let uri = invoke(&mut vm, "Landroid/net/Uri;", "parse", &[S(text.into())])?;
        assert_eq!(
            invoke(&mut vm, "Landroid/net/Uri;", "getPath", &[uri])?,
            S(path.into())
        );
    }
    let request = vm.object(
        "Landroid/webkit/WebResourceRequest;",
        "url",
        S("https://example.org/path".into()),
    )?;
    let uri = invoke(
        &mut vm,
        "Landroid/webkit/WebResourceRequest;",
        "getUrl",
        &[request],
    )?;
    assert_eq!(
        invoke(&mut vm, "Landroid/net/Uri;", "toString", &[uri])?,
        S("https://example.org/path".into())
    );
    let context = vm.alloc("Landroid/content/Context;")?;
    let resources = invoke(
        &mut vm,
        "Landroid/content/Context;",
        "getResources",
        &[context.clone()],
    )?;
    let metrics = invoke(
        &mut vm,
        "Landroid/content/res/Resources;",
        "getDisplayMetrics",
        &[resources],
    )?;
    assert_eq!(
        vm.field(
            &metrics,
            "Landroid/util/DisplayMetrics;:widthPixels",
            "width"
        )?,
        &N(800)
    );
    let (view, _) = browser_fixture(&mut vm, vec![])?;
    vm.set(&view, ":context", context.clone())?;
    assert_eq!(
        invoke(
            &mut vm,
            "Landroid/view/View;",
            "getContext",
            &[view.clone()]
        )?,
        context
    );
    invoke(
        &mut vm,
        "Landroid/view/View;",
        "layout",
        &[view.clone(), N(0), N(0), N(800), N(600)],
    )?;
    assert!(invoke(
        &mut vm,
        "Landroid/view/View;",
        "layout",
        &[view.clone(), N(0), N(0), N(4097), N(600)]
    )
    .is_err());
    assert_eq!(vm.field(&view, ":width", "width")?, &N(800));
    Ok(())
}

#[test]
fn webview_interception_returns_guest_bytes_without_network() -> Result<()> {
    struct Driver(std::sync::Arc<std::sync::Mutex<Vec<crate::Response>>>);
    impl crate::Browser for Driver {
        fn exchange(
            &mut self,
            command: crate::BrowserCommand,
            _: &AtomicBool,
            _: std::time::Instant,
        ) -> Result<crate::BrowserEvent> {
            Ok(match command {
                crate::BrowserCommand::Navigate { url, .. } => crate::BrowserEvent::Request {
                    id: 1,
                    url,
                    method: "GET".into(),
                    headers: Default::default(),
                    body: vec![],
                    main_frame: true,
                },
                crate::BrowserCommand::Respond { response, .. } => {
                    self.0.lock().unwrap().push(response);
                    crate::BrowserEvent::Idle
                }
                _ => crate::BrowserEvent::Idle,
            })
        }
        fn close(&mut self) {}
    }
    let (mut unit, mut method) = guest(3, &[0x0054, 0, 0x0011]);
    unit.data[2] = 3;
    method.name = "shouldInterceptRequest".into();
    let mut field = Member::host("LTest;", "response");
    field.key = "response".into();
    unit.fields.push(field);
    unit.methods.push(method);
    unit.bodies.insert(
        "LTest;".into(),
        [("shouldInterceptRequest".into(), vec![0])].into(),
    );
    let mut program = Program::default();
    program.units.push(unit);
    program.test_class("LTest;", "Landroid/webkit/WebViewClient;", 0);
    let cancel = AtomicBool::new(false);
    let mut vm = fixture(&program, &cancel);
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    let client = vm.alloc("LTest;")?;
    let bytes = vm.stream("Ljava/io/ByteArrayInputStream;", vec![0, 255, 128])?;
    let response = vm.alloc("Landroid/webkit/WebResourceResponse;")?;
    invoke(
        &mut vm,
        "Landroid/webkit/WebResourceResponse;",
        "<init>",
        &[
            response.clone(),
            S("application/octet-stream".into()),
            N(0),
            bytes,
        ],
    )?;
    vm.set(&client, "response", response)?;
    let (view, _) = browser_fixture(&mut vm, vec![])?;
    let delivered = std::sync::Arc::new(std::sync::Mutex::new(vec![]));
    vm.get(&view)?
        .browser
        .as_ref()
        .unwrap()
        .lock()
        .unwrap()
        .driver = Some(Box::new(Driver(delivered.clone())));
    invoke(
        &mut vm,
        "Landroid/webkit/WebView;",
        "setWebViewClient",
        &[view.clone(), client],
    )?;
    invoke(
        &mut vm,
        "Landroid/webkit/WebView;",
        "loadUrl",
        &[view, S("https://fixture.test/data".into())],
    )?;
    let delivered = delivered.lock().unwrap();
    assert_eq!(delivered.len(), 1);
    assert_eq!(delivered[0].body, [0, 255, 128]);
    assert_eq!(delivered[0].status, 200);
    Ok(())
}

#[test]
fn webview_navigation_error_reaches_guest_client() -> Result<()> {
    let (mut unit, mut method) = guest(4, &[0x035b, 0, 0x000e]);
    unit.data[2] = 4;
    method.name = "onReceivedError".into();
    let mut field = Member::host("LTest;", "error");
    field.key = "error".into();
    unit.fields.push(field);
    unit.methods.push(method);
    unit.bodies.insert(
        "LTest;".into(),
        [("onReceivedError".into(), vec![0])].into(),
    );
    let mut program = Program::default();
    program.units.push(unit);
    program.test_class("LTest;", "Landroid/webkit/WebViewClient;", 0);
    let cancel = AtomicBool::new(false);
    let mut vm = fixture(&program, &cancel);
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    let client = vm.alloc("LTest;")?;
    let (view, _) = browser_fixture(
        &mut vm,
        vec![crate::BrowserEvent::NavigationError {
            url: "https://fixture.test/".into(),
            method: "GET".into(),
            code: -2,
            description: "failed".into(),
            main_frame: true,
        }],
    )?;
    invoke(
        &mut vm,
        "Landroid/webkit/WebView;",
        "setWebViewClient",
        &[view.clone(), client.clone()],
    )?;
    invoke(
        &mut vm,
        "Landroid/webkit/WebView;",
        "loadUrl",
        &[view, S("https://fixture.test/".into())],
    )?;
    let error = vm.field(&client, "error", "callback")?.clone();
    assert_eq!(
        invoke(
            &mut vm,
            "Landroid/webkit/WebResourceError;",
            "getErrorCode",
            &[error]
        )?,
        N(-2)
    );
    Ok(())
}

#[test]
fn stopping_webview_does_not_discard_queued_evaluations() -> Result<()> {
    let mut vm = blank();
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    let (view, closed) = browser_fixture(
        &mut vm,
        vec![crate::BrowserEvent::Evaluation {
            id: 1,
            json: "null".into(),
        }],
    )?;
    vm.set(&view, ":evaluation:1", N(0))?;
    invoke(
        &mut vm,
        "Landroid/webkit/WebView;",
        "stopLoading",
        &[view.clone()],
    )?;
    assert!(!vm.get(&view)?.fields.contains_key(":evaluation:1"));
    assert_eq!(closed.load(Ordering::Relaxed), 0);
    drop(vm);
    assert_eq!(closed.load(Ordering::Relaxed), 1);
    Ok(())
}

#[test]
fn webview_capability_count_and_cancel_are_checked_before_opening() -> Result<()> {
    struct Unavailable;
    impl crate::Host for Unavailable {
        fn get(&self, _: &url::Url, _: &crate::Headers, _: &AtomicBool) -> Result<crate::Response> {
            bail!("unexpected network")
        }
    }
    struct Web(
        std::cell::Cell<usize>,
        std::sync::Arc<std::sync::atomic::AtomicUsize>,
    );
    impl crate::Host for Web {
        fn open_browser(&self) -> Result<Box<dyn crate::Browser>> {
            self.0.set(self.0.get() + 1);
            Ok(Box::new(TestBrowser {
                events: Default::default(),
                closed: self.1.clone(),
            }))
        }
        fn get(&self, _: &url::Url, _: &crate::Headers, _: &AtomicBool) -> Result<crate::Response> {
            bail!("unexpected network")
        }
    }
    let closed = std::sync::Arc::new(std::sync::atomic::AtomicUsize::new(0));
    let host = Web(std::cell::Cell::new(0), closed.clone());
    let cancel = AtomicBool::new(false);
    let program = Program::default();
    let mut vm = fixture(&program, &cancel);
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    let context = vm.alloc("Landroid/content/Context;")?;
    let view = vm.alloc("Landroid/webkit/WebView;")?;
    for host in [None, Some(&Unavailable as &dyn crate::Host)] {
        vm.host = host;
        let error = invoke(
            &mut vm,
            "Landroid/webkit/WebView;",
            "<init>",
            &[view.clone(), context.clone()],
        )
        .unwrap_err();
        assert!(matches!(
            error.downcast_ref(),
            Some(GuestException::Raised(
                "Landroid/util/AndroidRuntimeException;",
                _
            ))
        ));
    }
    vm.host = Some(&host);
    cancel.store(true, Ordering::Relaxed);
    assert!(invoke(
        &mut vm,
        "Landroid/webkit/WebView;",
        "<init>",
        &[view, context.clone()]
    )
    .is_err());
    assert_eq!(host.0.get(), 0);
    cancel.store(false, Ordering::Relaxed);
    for _ in 0..4 {
        let view = vm.alloc("Landroid/webkit/WebView;")?;
        invoke(
            &mut vm,
            "Landroid/webkit/WebView;",
            "<init>",
            &[view, context.clone()],
        )?;
    }
    let view = vm.alloc("Landroid/webkit/WebView;")?;
    assert!(invoke(
        &mut vm,
        "Landroid/webkit/WebView;",
        "<init>",
        &[view, context]
    )
    .is_err());
    assert_eq!(host.0.get(), 4);
    drop(vm);
    assert_eq!(closed.load(Ordering::Relaxed), 4);
    Ok(())
}

#[test]
fn annotated_media_callback_executes_guest_code_and_rejects_unexposed_calls() -> Result<()> {
    let (mut unit, mut method) = guest(2, &[0x015b, 0, 0x000e]);
    unit.data[2] = 2;
    unit.data.resize(160, 0);
    unit.data[76..80].copy_from_slice(&128u32.to_le_bytes());
    unit.data[92..96].copy_from_slice(&112u32.to_le_bytes());
    unit.data[136..140].copy_from_slice(&144u32.to_le_bytes());
    unit.data[144..148].copy_from_slice(&1u32.to_le_bytes());
    unit.data[148..150].copy_from_slice(&1u16.to_le_bytes());
    unit.types = vec!["V".into(), "Ljava/lang/String;".into()];
    method.name = "mediaFound".into();
    method.shorty = Some("VL".into());
    let mut field = Member::host("LTest;", "value");
    field.key = "value".into();
    unit.fields.push(field);
    unit.methods.push(method);
    unit.javascript.insert(0);
    unit.bodies
        .insert("LTest;".into(), [("mediaFound".into(), vec![0])].into());
    let mut program = Program::default();
    program.units.push(unit);
    program.test_class("LTest;", "Ljava/lang/Object;", 0);
    program.test_class("LChild;", "LTest;", 0);
    let cancel = AtomicBool::new(false);
    let mut vm = fixture(&program, &cancel);
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    let receiver = vm.alloc("LChild;")?;
    for method in ["mediaFound", "notExposed"] {
        vm.set(&receiver, "value", N(0))?;
        let events = vec![
            crate::BrowserEvent::Idle,
            crate::BrowserEvent::JavascriptCall {
                name: "media".into(),
                method: method.into(),
                arguments: vec!["https://fixture.invalid/video.m3u8".into()],
            },
        ];
        let (view, closed) = browser_fixture(&mut vm, events)?;
        invoke(
            &mut vm,
            "Landroid/webkit/WebView;",
            "addJavascriptInterface",
            &[view.clone(), receiver.clone(), S("media".into())],
        )?;
        let result = invoke(
            &mut vm,
            "Landroid/webkit/WebView;",
            "loadUrl",
            &[view.clone(), S("https://fixture.invalid/".into())],
        );
        if method == "mediaFound" {
            result?;
            assert_eq!(
                vm.field(&receiver, "value", "guest result")?.text()?,
                "https://fixture.invalid/video.m3u8"
            );
            invoke(&mut vm, "Landroid/webkit/WebView;", "destroy", &[view])?;
        } else {
            assert!(result.err().unwrap().to_string().contains("unexposed"));
            assert_eq!(vm.field(&receiver, "value", "guest result")?, &N(0));
        }
        assert_eq!(closed.load(std::sync::atomic::Ordering::Relaxed), 1);
    }
    drop(vm);
    let parent = &program.units[0].methods[0];
    let mut override_method = parent.under("LChild;");
    override_method.code = parent.code;
    program.units[0].methods.push(override_method);
    program.units[0].bodies.insert("LChild;".into(), [("mediaFound".into(), vec![1])].into());
    let mut vm = fixture(&program, &cancel);
    vm.bytes = 1 << 20;
    vm.steps = 10000;
    let receiver = vm.alloc("LChild;")?;
    let (view, closed) = browser_fixture(&mut vm, vec![crate::BrowserEvent::Idle, crate::BrowserEvent::JavascriptCall {
        name: "media".into(), method: "mediaFound".into(), arguments: vec!["https://fixture.invalid/video.m3u8".into()],
    }])?;
    invoke(&mut vm, "Landroid/webkit/WebView;", "addJavascriptInterface", &[view.clone(), receiver.clone(), S("media".into())])?;
    assert!(invoke(&mut vm, "Landroid/webkit/WebView;", "loadUrl", &[view, S("https://fixture.invalid/".into())]).unwrap_err().to_string().contains("unexposed"));
    assert_eq!(closed.load(Ordering::Relaxed), 1);
    Ok(())
}

#[test]
fn an_empty_guest_jar_keeps_opaque_host_cookies_but_no_cookies_is_explicit() -> Result<()> {
    struct Web(std::cell::RefCell<Vec<Option<String>>>);
    impl crate::Host for Web {
        fn get(&self, _: &url::Url, headers: &crate::Headers, _: &AtomicBool) -> Result<crate::Response> {
            self.0.borrow_mut().push(headers.iter().find(|(k,_)| k.eq_ignore_ascii_case("cookie")).map(|(_,v)| v.clone()));
            Ok(crate::Response { status: 200, headers: Default::default(), body: vec![] })
        }
    }
    let web = Web(Default::default());
    let mut vm = blank();
    vm.host = Some(&web);
    let call = vm.alloc("Lokhttp3/Call;")?;
    let request = vm.object("Lokhttp3/Request;", "url", S("https://example.org/".into()))?;
    let jar = vm.alloc("Lokhttp3/CookieJar;")?;
    vm.set(&call, "request", request)?;
    vm.set(&call, "cookieJar", jar.clone())?;
    vm.exchange(&call, true)?;
    vm.set(&jar, "name", S("NO_COOKIES".into()))?;
    vm.exchange(&call, true)?;
    assert_eq!(*web.0.borrow(), vec![None, Some(String::new())]);
    Ok(())
}

/// `run` answers every connection with one byte that counts them, as a server's accept loop does.
fn accept_loop() -> std::sync::Arc<Program> {
    let (mut unit, mut run) = guest(
        4,
        &[
            0x3054, 0, // v0 = this.server
            0x106e, 1, 0x0000, 0x010c, // v1 = v0.accept()
            0x106e, 2, 0x0001, 0x020c, // v2 = v1.getOutputStream()
            0x3152, 1, 0x01d8, 0x0101, 0x3159, 1, // v1 = ++this.count
            0x206e, 3, 0x0012, // v2.write(v1)
            0xef28, // back to accept
        ],
    );
    unit.data[2] = 1;
    for name in ["server", "count"] {
        let mut field = Member::host("LTest;", name);
        field.key = name.into();
        unit.fields.push(field);
    }
    run.name = "run".into();
    unit.methods = vec![
        run,
        Member::host("Ljava/net/ServerSocket;", "accept"),
        Member::host("Ljava/net/Socket;", "getOutputStream"),
        Member::host("Ljava/io/OutputStream;", "write"),
    ];
    let named = [("run".into(), vec![0])].into();
    unit.bodies.insert("LTest;".into(), named);
    let mut program = Program::default();
    program.units.push(unit);
    program.test_class("LTest;", "Ljava/lang/Object;", 0);
    program.into()
}

#[test]
fn a_guest_server_waits_answers_again_and_outlives_a_failed_answer() -> Result<()> {
    struct Listening;
    impl crate::Host for Listening {
        fn get(&self, _: &url::Url, _: &crate::Headers, _: &AtomicBool) -> Result<crate::Response> {
            bail!("unexpected network")
        }
        fn listen(&self) -> Option<u16> {
            Some(40123)
        }
    }
    const THREAD: &str = "Ljava/lang/Thread;";
    let program = accept_loop();
    let cancel = AtomicBool::new(false);
    let mut vm = fixture(&program, &cancel);
    (vm.bytes, vm.steps) = (1 << 20, 100000);
    vm.host = Some(&Listening);
    let server = vm.alloc("Ljava/net/ServerSocket;")?;
    let bind = [server.clone(), N(0)];
    invoke(&mut vm, "Ljava/net/ServerSocket;", "<init>", &bind)?;
    let work = vm.object("LTest;", "server", server)?;
    vm.set(&work, "count", N(0))?;
    let thread = vm.object(THREAD, "work", work)?;
    let one = std::slice::from_ref(&thread);
    assert_eq!(invoke(&mut vm, THREAD, "isAlive", one)?, N(0));
    invoke(&mut vm, THREAD, "start", one)?;
    assert_eq!(invoke(&mut vm, THREAD, "isAlive", one)?, N(1));
    assert_eq!(vm.serve(40123, vec![])?, [1]);
    assert!(vm.serve(40124, vec![]).is_err());

    // The package's own client reaches it without the host.
    let request = "http://127.0.0.1:40123/x";
    let request = vm.object("Lokhttp3/Request;", "url", S(request.into()))?;
    let call = vm.object("Lokhttp3/Call;", "request", request)?;
    let error = vm.exchange(&call, false).unwrap_err().to_string();
    assert_eq!(error, "virtual HTTP head");

    for _ in 0..50 {
        vm.alloc("LGarbage;")?;
    }
    let mut kept = crate::LocalServer::new(&program, &mut vm)?;
    drop(vm);
    let mut ask = |cancel| kept.serve(40123, vec![], &AtomicBool::new(cancel), &Listening);
    assert_eq!(ask(false)?, [3]);
    assert!(ask(true).is_err());
    assert_eq!(ask(false)?, [4]);
    assert!(kept.objects() < 20, "{}", kept.objects());
    Ok(())
}

#[test]
fn an_answer_of_a_guest_server_is_read_whole() -> Result<()> {
    let read = |text: &str| crate::server::parse_reply(text.as_bytes());
    let plain = read("HTTP/1.1 206 Partial \r\nContent-Length: 3\r\nX: a:b\r\n\r\nabc")?;
    assert_eq!((plain.status, &*plain.body), (206, &b"abc"[..]));
    assert_eq!(plain.headers["x"], "a:b");
    let head = "HTTP/1.1 200 OK \r\nTransfer-Encoding: chunked\r\n\r\n";
    let parts = read(&format!("{head}3\r\nabc\r\na;x=1\r\n0123456789\r\n0\r\n\r\n"))?;
    assert_eq!(parts.body, b"abc0123456789");
    for bad in ["3\r\nab", "3\r\nabc\r\n", "zz\r\n", "ffffffffffffffff\r\nabc\r\n"] {
        assert!(read(&format!("{head}{bad}")).is_err(), "{bad}");
    }
    assert!(read("HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\nabc").is_err());
    assert!(read("HTTP/1.1 200 OK\r\n").is_err());
    Ok(())
}

#[test]
fn java_readers_writers_and_matchers_follow_the_platform() -> Result<()> {
    let mut vm = blank();
    (vm.steps, vm.bytes) = (100000, 1 << 20);
    let text = |s: &str| S(s.into());
    let make = |vm: &mut Vm, class: &str, args: &[V]| -> Result<V> {
        let r = vm.alloc(class)?;
        invoke(vm, class, "<init>", &[&[r.clone()], args].concat())?;
        Ok(r)
    };
    let bytes = vm.byte_array("[B", b"GET /\r\n\nx\ry!!")?;
    let input = [bytes, N(0), N(11)];
    let input = make(&mut vm, "Ljava/io/ByteArrayInputStream;", &input)?;
    let class = "Ljava/io/BufferedInputStream;";
    let input = make(&mut vm, class, &[input, N(8192)])?;
    invoke(&mut vm, class, "mark", &[input.clone(), N(8192)])?;
    let into = vm.byte_array("[B", &[0; 32])?;
    let read = [input.clone(), into, N(0), N(32)];
    assert_eq!(invoke(&mut vm, class, "read", &read)?, N(11));
    assert_eq!(invoke(&mut vm, class, "read", &read)?, N(-1));
    invoke(&mut vm, class, "reset", &[input.clone()])?;
    let skip = [input.clone(), N(4), N(0)];
    assert_eq!(invoke(&mut vm, class, "skip", &skip)?, N(4));
    let reader = make(&mut vm, "Ljava/io/InputStreamReader;", &[input])?;
    let class = "Ljava/io/BufferedReader;";
    let reader = make(&mut vm, class, &[reader])?;
    for line in [text("/"), text(""), text("x"), text("y"), N(0)] {
        assert_eq!(invoke(&mut vm, class, "readLine", &[reader.clone()])?, line);
    }

    let out = make(&mut vm, "Ljava/io/ByteArrayOutputStream;", &[])?;
    let charset = [out.clone(), text("ISO-8859-1")];
    let writer = make(&mut vm, "Ljava/io/OutputStreamWriter;", &charset)?;
    let class = "Ljava/io/PrintWriter;";
    let writer = make(&mut vm, class, &[writer, N(0)])?;
    assert_eq!(invoke(&mut vm, class, "append", &[writer.clone(), text("é")])?, writer);
    invoke(&mut vm, class, "print", &[writer.clone(), text("b")])?;
    invoke(&mut vm, class, "flush", &[writer])?;
    assert_eq!(vm.unread(&out)?, [0xe9, b'b']);

    let class = "Ljava/util/StringTokenizer;";
    let words = make(&mut vm, class, &[text("a&&b"), text("&")])?;
    for word in ["a", "b"] {
        assert_eq!(invoke(&mut vm, class, "nextToken", &[words.clone()])?, text(word));
    }
    assert_eq!(invoke(&mut vm, class, "hasMoreTokens", &[words.clone()])?, N(0));
    assert!(invoke(&mut vm, class, "nextToken", &[words]).is_err());

    let pattern = [text("([a-z])(\\d)?"), N(2)];
    let pattern = invoke(&mut vm, "Ljava/util/regex/Pattern;", "compile", &pattern)?;
    let class = "Ljava/util/regex/Matcher;";
    let matcher = [pattern, text("A1-b")];
    let matcher = invoke(&mut vm, "Ljava/util/regex/Pattern;", "matcher", &matcher)?;
    assert!(invoke(&mut vm, class, "group", &[matcher.clone()]).is_err());
    for (whole, digit) in [("A1", text("1")), ("b", N(0))] {
        assert_eq!(invoke(&mut vm, class, "find", &[matcher.clone()])?, N(1));
        assert_eq!(invoke(&mut vm, class, "group", &[matcher.clone()])?, text(whole));
        assert_eq!(invoke(&mut vm, class, "group", &[matcher.clone(), N(2)])?, digit);
    }
    assert_eq!(invoke(&mut vm, class, "find", &[matcher.clone()])?, N(0));
    assert_eq!(invoke(&mut vm, class, "matches", &[matcher])?, N(0));

    let class = "Ljava/lang/String;";
    for (name, args, wanted) in [
        ("indexOf", vec![text("한a:b:"), N(58)], N(2)),
        ("indexOf", vec![text("한a:b:"), text(":"), N(3)], N(4)),
        ("indexOf", vec![text("ab"), text("c")], N(-1)),
        ("trim", vec![text("\u{1} a\u{a0} ")], text("a\u{a0}")),
        ("matches", vec![text("Close"), text("(?i).*close.*")], N(1)),
        ("equalsIgnoreCase", vec![text("A"), N(0)], N(0)),
        ("equalsIgnoreCase", vec![text("É"), text("é")], N(1)),
    ] {
        assert_eq!(invoke(&mut vm, class, name, &args)?, wanted, "{name}");
    }
    let parts = invoke(&mut vm, class, "split", &[text("a;;b;;"), text(";")])?;
    assert_eq!(vm.get(&parts)?.items, [text("a"), text(""), text("b")]);

    let class = "Ljava/nio/charset/CharsetEncoder;";
    for (name, fits) in [("US-ASCII", 0), ("ISO-8859-1", 1), ("UTF-8", 1), ("EUC-KR", 0)] {
        let encoder = vm.object(class, "charset", text(name))?;
        assert_eq!(invoke(&mut vm, class, "canEncode", &[encoder, text("é")])?, N(fits));
    }

    let track = make(&mut vm, TRACK, &[text("u"), text("en")])?;
    let copy = [track.clone(), text("v"), N(0), N(2), N(0)];
    let copy = invoke(&mut vm, TRACK, "copy$default", &copy)?;
    for (track, url) in [(track, "u"), (copy, "v")] {
        assert_eq!(invoke(&mut vm, TRACK, "getUrl", &[track.clone()])?, text(url));
        assert_eq!(invoke(&mut vm, TRACK, "getLang", &[track])?, text("en"));
    }

    let class = "Lokhttp3/OkHttpClient$Builder;";
    let builder = make(&mut vm, class, &[])?;
    let list = invoke(&mut vm, class, "interceptors", &[builder.clone()])?;
    assert!(vm.get(&list)?.items.is_empty());
    let pool = make(&mut vm, "Lokhttp3/ConnectionPool;", &[N(10), N(2)])?;
    assert_eq!(invoke(&mut vm, class, "connectionPool", &[builder.clone(), pool])?, builder);
    Ok(())
}
