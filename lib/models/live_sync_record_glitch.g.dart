// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'live_sync_record_glitch.dart';

// **************************************************************************
// IsarCollectionGenerator
// **************************************************************************

// coverage:ignore-file
// ignore_for_file: duplicate_ignore, non_constant_identifier_names, constant_identifier_names, invalid_use_of_protected_member, unnecessary_cast, prefer_const_constructors, lines_longer_than_80_chars, require_trailing_commas, inference_failure_on_function_invocation, unnecessary_parenthesis, unnecessary_raw_strings, unnecessary_null_checks, join_return_with_assignment, prefer_final_locals, avoid_js_rounded_ints, avoid_positional_boolean_parameters, always_specify_types, experimental_member_use

extension GetLiveSyncRecordGlitchCollection on Isar {
  IsarCollection<LiveSyncRecordGlitch> get liveSyncRecordGlitchs =>
      this.collection();
}

const LiveSyncRecordGlitchSchema = CollectionSchema(
  name: r'LiveSyncRecordGlitch',
  id: 4178949688633872400,
  properties: {
    r'data': PropertySchema(id: 0, name: r'data', type: IsarType.string),
    r'entity': PropertySchema(id: 1, name: r'entity', type: IsarType.string),
    r'key': PropertySchema(id: 2, name: r'key', type: IsarType.string),
    r'kind': PropertySchema(id: 3, name: r'kind', type: IsarType.string),
    r'scope': PropertySchema(id: 4, name: r'scope', type: IsarType.string),
    r'sealed': PropertySchema(id: 5, name: r'sealed', type: IsarType.bool),
    r'urgent': PropertySchema(id: 6, name: r'urgent', type: IsarType.bool),
  },

  estimateSize: _liveSyncRecordGlitchEstimateSize,
  serialize: _liveSyncRecordGlitchSerialize,
  deserialize: _liveSyncRecordGlitchDeserialize,
  deserializeProp: _liveSyncRecordGlitchDeserializeProp,
  idName: r'id',
  indexes: {
    r'key': IndexSchema(
      id: -4906094122524121629,
      name: r'key',
      unique: true,
      replace: true,
      properties: [
        IndexPropertySchema(
          name: r'key',
          type: IndexType.hash,
          caseSensitive: true,
        ),
      ],
    ),
    r'scope_kind': IndexSchema(
      id: 2448537454123009150,
      name: r'scope_kind',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'scope',
          type: IndexType.hash,
          caseSensitive: true,
        ),
        IndexPropertySchema(
          name: r'kind',
          type: IndexType.hash,
          caseSensitive: true,
        ),
      ],
    ),
    r'entity': IndexSchema(
      id: -5285054254130720380,
      name: r'entity',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'entity',
          type: IndexType.hash,
          caseSensitive: true,
        ),
      ],
    ),
    r'urgent_scope_kind': IndexSchema(
      id: 4056585808154050708,
      name: r'urgent_scope_kind',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'urgent',
          type: IndexType.value,
          caseSensitive: false,
        ),
        IndexPropertySchema(
          name: r'scope',
          type: IndexType.hash,
          caseSensitive: true,
        ),
        IndexPropertySchema(
          name: r'kind',
          type: IndexType.hash,
          caseSensitive: true,
        ),
      ],
    ),
  },
  links: {},
  embeddedSchemas: {},

  getId: _liveSyncRecordGlitchGetId,
  getLinks: _liveSyncRecordGlitchGetLinks,
  attach: _liveSyncRecordGlitchAttach,
  version: '3.4.1',
);

int _liveSyncRecordGlitchEstimateSize(
  LiveSyncRecordGlitch object,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  var bytesCount = offsets.last;
  bytesCount += 3 + object.data.length * 3;
  bytesCount += 3 + object.entity.length * 3;
  bytesCount += 3 + object.key.length * 3;
  bytesCount += 3 + object.kind.length * 3;
  bytesCount += 3 + object.scope.length * 3;
  return bytesCount;
}

void _liveSyncRecordGlitchSerialize(
  LiveSyncRecordGlitch object,
  IsarWriter writer,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  writer.writeString(offsets[0], object.data);
  writer.writeString(offsets[1], object.entity);
  writer.writeString(offsets[2], object.key);
  writer.writeString(offsets[3], object.kind);
  writer.writeString(offsets[4], object.scope);
  writer.writeBool(offsets[5], object.sealed);
  writer.writeBool(offsets[6], object.urgent);
}

LiveSyncRecordGlitch _liveSyncRecordGlitchDeserialize(
  Id id,
  IsarReader reader,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  final object = LiveSyncRecordGlitch();
  object.data = reader.readString(offsets[0]);
  object.entity = reader.readString(offsets[1]);
  object.id = id;
  object.key = reader.readString(offsets[2]);
  object.kind = reader.readString(offsets[3]);
  object.scope = reader.readString(offsets[4]);
  object.sealed = reader.readBool(offsets[5]);
  object.urgent = reader.readBool(offsets[6]);
  return object;
}

P _liveSyncRecordGlitchDeserializeProp<P>(
  IsarReader reader,
  int propertyId,
  int offset,
  Map<Type, List<int>> allOffsets,
) {
  switch (propertyId) {
    case 0:
      return (reader.readString(offset)) as P;
    case 1:
      return (reader.readString(offset)) as P;
    case 2:
      return (reader.readString(offset)) as P;
    case 3:
      return (reader.readString(offset)) as P;
    case 4:
      return (reader.readString(offset)) as P;
    case 5:
      return (reader.readBool(offset)) as P;
    case 6:
      return (reader.readBool(offset)) as P;
    default:
      throw IsarError('Unknown property with id $propertyId');
  }
}

Id _liveSyncRecordGlitchGetId(LiveSyncRecordGlitch object) {
  return object.id;
}

List<IsarLinkBase<dynamic>> _liveSyncRecordGlitchGetLinks(
  LiveSyncRecordGlitch object,
) {
  return [];
}

void _liveSyncRecordGlitchAttach(
  IsarCollection<dynamic> col,
  Id id,
  LiveSyncRecordGlitch object,
) {
  object.id = id;
}

extension LiveSyncRecordGlitchByIndex on IsarCollection<LiveSyncRecordGlitch> {
  Future<LiveSyncRecordGlitch?> getByKey(String key) {
    return getByIndex(r'key', [key]);
  }

  LiveSyncRecordGlitch? getByKeySync(String key) {
    return getByIndexSync(r'key', [key]);
  }

  Future<bool> deleteByKey(String key) {
    return deleteByIndex(r'key', [key]);
  }

  bool deleteByKeySync(String key) {
    return deleteByIndexSync(r'key', [key]);
  }

  Future<List<LiveSyncRecordGlitch?>> getAllByKey(List<String> keyValues) {
    final values = keyValues.map((e) => [e]).toList();
    return getAllByIndex(r'key', values);
  }

  List<LiveSyncRecordGlitch?> getAllByKeySync(List<String> keyValues) {
    final values = keyValues.map((e) => [e]).toList();
    return getAllByIndexSync(r'key', values);
  }

  Future<int> deleteAllByKey(List<String> keyValues) {
    final values = keyValues.map((e) => [e]).toList();
    return deleteAllByIndex(r'key', values);
  }

  int deleteAllByKeySync(List<String> keyValues) {
    final values = keyValues.map((e) => [e]).toList();
    return deleteAllByIndexSync(r'key', values);
  }

  Future<Id> putByKey(LiveSyncRecordGlitch object) {
    return putByIndex(r'key', object);
  }

  Id putByKeySync(LiveSyncRecordGlitch object, {bool saveLinks = true}) {
    return putByIndexSync(r'key', object, saveLinks: saveLinks);
  }

  Future<List<Id>> putAllByKey(List<LiveSyncRecordGlitch> objects) {
    return putAllByIndex(r'key', objects);
  }

  List<Id> putAllByKeySync(
    List<LiveSyncRecordGlitch> objects, {
    bool saveLinks = true,
  }) {
    return putAllByIndexSync(r'key', objects, saveLinks: saveLinks);
  }
}

extension LiveSyncRecordGlitchQueryWhereSort
    on QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QWhere> {
  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhere>
  anyId() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(const IdWhereClause.any());
    });
  }
}

extension LiveSyncRecordGlitchQueryWhere
    on QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QWhereClause> {
  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  idEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(lower: id, upper: id));
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  idNotEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            )
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            );
      } else {
        return query
            .addWhereClause(
              IdWhereClause.greaterThan(lower: id, includeLower: false),
            )
            .addWhereClause(
              IdWhereClause.lessThan(upper: id, includeUpper: false),
            );
      }
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  idGreaterThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.greaterThan(lower: id, includeLower: include),
      );
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  idLessThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.lessThan(upper: id, includeUpper: include),
      );
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  idBetween(
    Id lowerId,
    Id upperId, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.between(
          lower: lowerId,
          includeLower: includeLower,
          upper: upperId,
          includeUpper: includeUpper,
        ),
      );
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  keyEqualTo(String key) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IndexWhereClause.equalTo(indexName: r'key', value: [key]),
      );
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  keyNotEqualTo(String key) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'key',
                lower: [],
                upper: [key],
                includeUpper: false,
              ),
            )
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'key',
                lower: [key],
                includeLower: false,
                upper: [],
              ),
            );
      } else {
        return query
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'key',
                lower: [key],
                includeLower: false,
                upper: [],
              ),
            )
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'key',
                lower: [],
                upper: [key],
                includeUpper: false,
              ),
            );
      }
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  scopeEqualToAnyKind(String scope) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IndexWhereClause.equalTo(indexName: r'scope_kind', value: [scope]),
      );
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  scopeNotEqualToAnyKind(String scope) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'scope_kind',
                lower: [],
                upper: [scope],
                includeUpper: false,
              ),
            )
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'scope_kind',
                lower: [scope],
                includeLower: false,
                upper: [],
              ),
            );
      } else {
        return query
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'scope_kind',
                lower: [scope],
                includeLower: false,
                upper: [],
              ),
            )
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'scope_kind',
                lower: [],
                upper: [scope],
                includeUpper: false,
              ),
            );
      }
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  scopeKindEqualTo(String scope, String kind) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IndexWhereClause.equalTo(
          indexName: r'scope_kind',
          value: [scope, kind],
        ),
      );
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  scopeEqualToKindNotEqualTo(String scope, String kind) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'scope_kind',
                lower: [scope],
                upper: [scope, kind],
                includeUpper: false,
              ),
            )
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'scope_kind',
                lower: [scope, kind],
                includeLower: false,
                upper: [scope],
              ),
            );
      } else {
        return query
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'scope_kind',
                lower: [scope, kind],
                includeLower: false,
                upper: [scope],
              ),
            )
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'scope_kind',
                lower: [scope],
                upper: [scope, kind],
                includeUpper: false,
              ),
            );
      }
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  entityEqualTo(String entity) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IndexWhereClause.equalTo(indexName: r'entity', value: [entity]),
      );
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  entityNotEqualTo(String entity) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'entity',
                lower: [],
                upper: [entity],
                includeUpper: false,
              ),
            )
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'entity',
                lower: [entity],
                includeLower: false,
                upper: [],
              ),
            );
      } else {
        return query
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'entity',
                lower: [entity],
                includeLower: false,
                upper: [],
              ),
            )
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'entity',
                lower: [],
                upper: [entity],
                includeUpper: false,
              ),
            );
      }
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  urgentEqualToAnyScopeKind(bool urgent) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IndexWhereClause.equalTo(
          indexName: r'urgent_scope_kind',
          value: [urgent],
        ),
      );
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  urgentNotEqualToAnyScopeKind(bool urgent) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'urgent_scope_kind',
                lower: [],
                upper: [urgent],
                includeUpper: false,
              ),
            )
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'urgent_scope_kind',
                lower: [urgent],
                includeLower: false,
                upper: [],
              ),
            );
      } else {
        return query
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'urgent_scope_kind',
                lower: [urgent],
                includeLower: false,
                upper: [],
              ),
            )
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'urgent_scope_kind',
                lower: [],
                upper: [urgent],
                includeUpper: false,
              ),
            );
      }
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  urgentScopeEqualToAnyKind(bool urgent, String scope) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IndexWhereClause.equalTo(
          indexName: r'urgent_scope_kind',
          value: [urgent, scope],
        ),
      );
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  urgentEqualToScopeNotEqualToAnyKind(bool urgent, String scope) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'urgent_scope_kind',
                lower: [urgent],
                upper: [urgent, scope],
                includeUpper: false,
              ),
            )
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'urgent_scope_kind',
                lower: [urgent, scope],
                includeLower: false,
                upper: [urgent],
              ),
            );
      } else {
        return query
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'urgent_scope_kind',
                lower: [urgent, scope],
                includeLower: false,
                upper: [urgent],
              ),
            )
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'urgent_scope_kind',
                lower: [urgent],
                upper: [urgent, scope],
                includeUpper: false,
              ),
            );
      }
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  urgentScopeKindEqualTo(bool urgent, String scope, String kind) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IndexWhereClause.equalTo(
          indexName: r'urgent_scope_kind',
          value: [urgent, scope, kind],
        ),
      );
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterWhereClause>
  urgentScopeEqualToKindNotEqualTo(bool urgent, String scope, String kind) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'urgent_scope_kind',
                lower: [urgent, scope],
                upper: [urgent, scope, kind],
                includeUpper: false,
              ),
            )
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'urgent_scope_kind',
                lower: [urgent, scope, kind],
                includeLower: false,
                upper: [urgent, scope],
              ),
            );
      } else {
        return query
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'urgent_scope_kind',
                lower: [urgent, scope, kind],
                includeLower: false,
                upper: [urgent, scope],
              ),
            )
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'urgent_scope_kind',
                lower: [urgent, scope],
                upper: [urgent, scope, kind],
                includeUpper: false,
              ),
            );
      }
    });
  }
}

extension LiveSyncRecordGlitchQueryFilter
    on
        QueryBuilder<
          LiveSyncRecordGlitch,
          LiveSyncRecordGlitch,
          QFilterCondition
        > {
  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  dataEqualTo(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(
          property: r'data',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  dataGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'data',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  dataLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'data',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  dataBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'data',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  dataStartsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.startsWith(
          property: r'data',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  dataEndsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.endsWith(
          property: r'data',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  dataContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.contains(
          property: r'data',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  dataMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.matches(
          property: r'data',
          wildcard: pattern,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  dataIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'data', value: ''),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  dataIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(property: r'data', value: ''),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  entityEqualTo(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(
          property: r'entity',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  entityGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'entity',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  entityLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'entity',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  entityBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'entity',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  entityStartsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.startsWith(
          property: r'entity',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  entityEndsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.endsWith(
          property: r'entity',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  entityContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.contains(
          property: r'entity',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  entityMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.matches(
          property: r'entity',
          wildcard: pattern,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  entityIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'entity', value: ''),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  entityIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(property: r'entity', value: ''),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  idEqualTo(Id value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'id', value: value),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  idGreaterThan(Id value, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'id',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  idLessThan(Id value, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'id',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  idBetween(
    Id lower,
    Id upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'id',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  keyEqualTo(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(
          property: r'key',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  keyGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'key',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  keyLessThan(String value, {bool include = false, bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'key',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  keyBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'key',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  keyStartsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.startsWith(
          property: r'key',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  keyEndsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.endsWith(
          property: r'key',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  keyContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.contains(
          property: r'key',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  keyMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.matches(
          property: r'key',
          wildcard: pattern,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  keyIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'key', value: ''),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  keyIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(property: r'key', value: ''),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  kindEqualTo(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(
          property: r'kind',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  kindGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'kind',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  kindLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'kind',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  kindBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'kind',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  kindStartsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.startsWith(
          property: r'kind',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  kindEndsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.endsWith(
          property: r'kind',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  kindContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.contains(
          property: r'kind',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  kindMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.matches(
          property: r'kind',
          wildcard: pattern,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  kindIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'kind', value: ''),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  kindIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(property: r'kind', value: ''),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  scopeEqualTo(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(
          property: r'scope',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  scopeGreaterThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'scope',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  scopeLessThan(
    String value, {
    bool include = false,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'scope',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  scopeBetween(
    String lower,
    String upper, {
    bool includeLower = true,
    bool includeUpper = true,
    bool caseSensitive = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'scope',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  scopeStartsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.startsWith(
          property: r'scope',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  scopeEndsWith(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.endsWith(
          property: r'scope',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  scopeContains(String value, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.contains(
          property: r'scope',
          value: value,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  scopeMatches(String pattern, {bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.matches(
          property: r'scope',
          wildcard: pattern,
          caseSensitive: caseSensitive,
        ),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  scopeIsEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'scope', value: ''),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  scopeIsNotEmpty() {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(property: r'scope', value: ''),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  sealedEqualTo(bool value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'sealed', value: value),
      );
    });
  }

  QueryBuilder<
    LiveSyncRecordGlitch,
    LiveSyncRecordGlitch,
    QAfterFilterCondition
  >
  urgentEqualTo(bool value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'urgent', value: value),
      );
    });
  }
}

extension LiveSyncRecordGlitchQueryObject
    on
        QueryBuilder<
          LiveSyncRecordGlitch,
          LiveSyncRecordGlitch,
          QFilterCondition
        > {}

extension LiveSyncRecordGlitchQueryLinks
    on
        QueryBuilder<
          LiveSyncRecordGlitch,
          LiveSyncRecordGlitch,
          QFilterCondition
        > {}

extension LiveSyncRecordGlitchQuerySortBy
    on QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QSortBy> {
  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  sortByData() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'data', Sort.asc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  sortByDataDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'data', Sort.desc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  sortByEntity() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'entity', Sort.asc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  sortByEntityDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'entity', Sort.desc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  sortByKey() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'key', Sort.asc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  sortByKeyDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'key', Sort.desc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  sortByKind() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.asc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  sortByKindDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.desc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  sortByScope() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'scope', Sort.asc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  sortByScopeDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'scope', Sort.desc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  sortBySealed() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sealed', Sort.asc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  sortBySealedDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sealed', Sort.desc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  sortByUrgent() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'urgent', Sort.asc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  sortByUrgentDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'urgent', Sort.desc);
    });
  }
}

extension LiveSyncRecordGlitchQuerySortThenBy
    on QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QSortThenBy> {
  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  thenByData() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'data', Sort.asc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  thenByDataDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'data', Sort.desc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  thenByEntity() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'entity', Sort.asc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  thenByEntityDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'entity', Sort.desc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  thenById() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.asc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  thenByIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.desc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  thenByKey() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'key', Sort.asc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  thenByKeyDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'key', Sort.desc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  thenByKind() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.asc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  thenByKindDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'kind', Sort.desc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  thenByScope() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'scope', Sort.asc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  thenByScopeDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'scope', Sort.desc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  thenBySealed() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sealed', Sort.asc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  thenBySealedDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'sealed', Sort.desc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  thenByUrgent() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'urgent', Sort.asc);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QAfterSortBy>
  thenByUrgentDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'urgent', Sort.desc);
    });
  }
}

extension LiveSyncRecordGlitchQueryWhereDistinct
    on QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QDistinct> {
  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QDistinct>
  distinctByData({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'data', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QDistinct>
  distinctByEntity({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'entity', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QDistinct>
  distinctByKey({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'key', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QDistinct>
  distinctByKind({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'kind', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QDistinct>
  distinctByScope({bool caseSensitive = true}) {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'scope', caseSensitive: caseSensitive);
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QDistinct>
  distinctBySealed() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'sealed');
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, LiveSyncRecordGlitch, QDistinct>
  distinctByUrgent() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'urgent');
    });
  }
}

extension LiveSyncRecordGlitchQueryProperty
    on
        QueryBuilder<
          LiveSyncRecordGlitch,
          LiveSyncRecordGlitch,
          QQueryProperty
        > {
  QueryBuilder<LiveSyncRecordGlitch, int, QQueryOperations> idProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'id');
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, String, QQueryOperations> dataProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'data');
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, String, QQueryOperations>
  entityProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'entity');
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, String, QQueryOperations> keyProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'key');
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, String, QQueryOperations> kindProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'kind');
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, String, QQueryOperations> scopeProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'scope');
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, bool, QQueryOperations> sealedProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'sealed');
    });
  }

  QueryBuilder<LiveSyncRecordGlitch, bool, QQueryOperations> urgentProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'urgent');
    });
  }
}
