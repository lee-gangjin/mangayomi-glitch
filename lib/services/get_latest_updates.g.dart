// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'get_latest_updates.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(getLatestUpdates)
final getLatestUpdatesProvider = GetLatestUpdatesFamily._();

final class GetLatestUpdatesProvider
    extends $FunctionalProvider<AsyncValue<MPages?>, MPages?, FutureOr<MPages?>>
    with $FutureModifier<MPages?>, $FutureProvider<MPages?> {
  GetLatestUpdatesProvider._({
    required GetLatestUpdatesFamily super.from,
    required ({
      Source source,
      int page,
      GlitchRequestCancellation? cancellation,
    })
    super.argument,
  }) : super(
         retry: null,
         name: r'getLatestUpdatesProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$getLatestUpdatesHash();

  @override
  String toString() {
    return r'getLatestUpdatesProvider'
        ''
        '$argument';
  }

  @$internal
  @override
  $FutureProviderElement<MPages?> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<MPages?> create(Ref ref) {
    final argument =
        this.argument
            as ({
              Source source,
              int page,
              GlitchRequestCancellation? cancellation,
            });
    return getLatestUpdates(
      ref,
      source: argument.source,
      page: argument.page,
      cancellation: argument.cancellation,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is GetLatestUpdatesProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$getLatestUpdatesHash() => r'c648d013d02bc2f07d5e0801799c2e7d5f29eacc';

final class GetLatestUpdatesFamily extends $Family
    with
        $FunctionalFamilyOverride<
          FutureOr<MPages?>,
          ({Source source, int page, GlitchRequestCancellation? cancellation})
        > {
  GetLatestUpdatesFamily._()
    : super(
        retry: null,
        name: r'getLatestUpdatesProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  GetLatestUpdatesProvider call({
    required Source source,
    required int page,
    GlitchRequestCancellation? cancellation,
  }) => GetLatestUpdatesProvider._(
    argument: (source: source, page: page, cancellation: cancellation),
    from: this,
  );

  @override
  String toString() => r'getLatestUpdatesProvider';
}
