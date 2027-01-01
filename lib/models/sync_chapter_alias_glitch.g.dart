// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sync_chapter_alias_glitch.dart';

// **************************************************************************
// IsarCollectionGenerator
// **************************************************************************

// coverage:ignore-file
// ignore_for_file: duplicate_ignore, non_constant_identifier_names, constant_identifier_names, invalid_use_of_protected_member, unnecessary_cast, prefer_const_constructors, lines_longer_than_80_chars, require_trailing_commas, inference_failure_on_function_invocation, unnecessary_parenthesis, unnecessary_raw_strings, unnecessary_null_checks, join_return_with_assignment, prefer_final_locals, avoid_js_rounded_ints, avoid_positional_boolean_parameters, always_specify_types, experimental_member_use

extension GetSyncChapterAliasGlitchCollection on Isar {
  IsarCollection<SyncChapterAliasGlitch> get syncChapterAliasGlitchs =>
      this.collection();
}

const SyncChapterAliasGlitchSchema = CollectionSchema(
  name: r'SyncChapterAliasGlitch',
  id: -1234909721879258000,
  properties: {
    r'chapterClientId': PropertySchema(
      id: 0,
      name: r'chapterClientId',
      type: IsarType.long,
    ),
  },

  estimateSize: _syncChapterAliasGlitchEstimateSize,
  serialize: _syncChapterAliasGlitchSerialize,
  deserialize: _syncChapterAliasGlitchDeserialize,
  deserializeProp: _syncChapterAliasGlitchDeserializeProp,
  idName: r'id',
  indexes: {
    r'chapterClientId': IndexSchema(
      id: -1080193126038056232,
      name: r'chapterClientId',
      unique: false,
      replace: false,
      properties: [
        IndexPropertySchema(
          name: r'chapterClientId',
          type: IndexType.value,
          caseSensitive: false,
        ),
      ],
    ),
  },
  links: {},
  embeddedSchemas: {},

  getId: _syncChapterAliasGlitchGetId,
  getLinks: _syncChapterAliasGlitchGetLinks,
  attach: _syncChapterAliasGlitchAttach,
  version: '3.4.1',
);

int _syncChapterAliasGlitchEstimateSize(
  SyncChapterAliasGlitch object,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  var bytesCount = offsets.last;
  return bytesCount;
}

void _syncChapterAliasGlitchSerialize(
  SyncChapterAliasGlitch object,
  IsarWriter writer,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  writer.writeLong(offsets[0], object.chapterClientId);
}

SyncChapterAliasGlitch _syncChapterAliasGlitchDeserialize(
  Id id,
  IsarReader reader,
  List<int> offsets,
  Map<Type, List<int>> allOffsets,
) {
  final object = SyncChapterAliasGlitch(
    chapterClientId: reader.readLong(offsets[0]),
    id: id,
  );
  return object;
}

P _syncChapterAliasGlitchDeserializeProp<P>(
  IsarReader reader,
  int propertyId,
  int offset,
  Map<Type, List<int>> allOffsets,
) {
  switch (propertyId) {
    case 0:
      return (reader.readLong(offset)) as P;
    default:
      throw IsarError('Unknown property with id $propertyId');
  }
}

Id _syncChapterAliasGlitchGetId(SyncChapterAliasGlitch object) {
  return object.id;
}

List<IsarLinkBase<dynamic>> _syncChapterAliasGlitchGetLinks(
  SyncChapterAliasGlitch object,
) {
  return [];
}

void _syncChapterAliasGlitchAttach(
  IsarCollection<dynamic> col,
  Id id,
  SyncChapterAliasGlitch object,
) {
  object.id = id;
}

extension SyncChapterAliasGlitchQueryWhereSort
    on QueryBuilder<SyncChapterAliasGlitch, SyncChapterAliasGlitch, QWhere> {
  QueryBuilder<SyncChapterAliasGlitch, SyncChapterAliasGlitch, QAfterWhere>
  anyId() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(const IdWhereClause.any());
    });
  }

  QueryBuilder<SyncChapterAliasGlitch, SyncChapterAliasGlitch, QAfterWhere>
  anyChapterClientId() {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        const IndexWhereClause.any(indexName: r'chapterClientId'),
      );
    });
  }
}

extension SyncChapterAliasGlitchQueryWhere
    on
        QueryBuilder<
          SyncChapterAliasGlitch,
          SyncChapterAliasGlitch,
          QWhereClause
        > {
  QueryBuilder<
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
    QAfterWhereClause
  >
  idEqualTo(Id id) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(IdWhereClause.between(lower: id, upper: id));
    });
  }

  QueryBuilder<
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
    QAfterWhereClause
  >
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

  QueryBuilder<
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
    QAfterWhereClause
  >
  idGreaterThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.greaterThan(lower: id, includeLower: include),
      );
    });
  }

  QueryBuilder<
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
    QAfterWhereClause
  >
  idLessThan(Id id, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IdWhereClause.lessThan(upper: id, includeUpper: include),
      );
    });
  }

  QueryBuilder<
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
    QAfterWhereClause
  >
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

  QueryBuilder<
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
    QAfterWhereClause
  >
  chapterClientIdEqualTo(int chapterClientId) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IndexWhereClause.equalTo(
          indexName: r'chapterClientId',
          value: [chapterClientId],
        ),
      );
    });
  }

  QueryBuilder<
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
    QAfterWhereClause
  >
  chapterClientIdNotEqualTo(int chapterClientId) {
    return QueryBuilder.apply(this, (query) {
      if (query.whereSort == Sort.asc) {
        return query
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'chapterClientId',
                lower: [],
                upper: [chapterClientId],
                includeUpper: false,
              ),
            )
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'chapterClientId',
                lower: [chapterClientId],
                includeLower: false,
                upper: [],
              ),
            );
      } else {
        return query
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'chapterClientId',
                lower: [chapterClientId],
                includeLower: false,
                upper: [],
              ),
            )
            .addWhereClause(
              IndexWhereClause.between(
                indexName: r'chapterClientId',
                lower: [],
                upper: [chapterClientId],
                includeUpper: false,
              ),
            );
      }
    });
  }

  QueryBuilder<
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
    QAfterWhereClause
  >
  chapterClientIdGreaterThan(int chapterClientId, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IndexWhereClause.between(
          indexName: r'chapterClientId',
          lower: [chapterClientId],
          includeLower: include,
          upper: [],
        ),
      );
    });
  }

  QueryBuilder<
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
    QAfterWhereClause
  >
  chapterClientIdLessThan(int chapterClientId, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IndexWhereClause.between(
          indexName: r'chapterClientId',
          lower: [],
          upper: [chapterClientId],
          includeUpper: include,
        ),
      );
    });
  }

  QueryBuilder<
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
    QAfterWhereClause
  >
  chapterClientIdBetween(
    int lowerChapterClientId,
    int upperChapterClientId, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addWhereClause(
        IndexWhereClause.between(
          indexName: r'chapterClientId',
          lower: [lowerChapterClientId],
          includeLower: includeLower,
          upper: [upperChapterClientId],
          includeUpper: includeUpper,
        ),
      );
    });
  }
}

extension SyncChapterAliasGlitchQueryFilter
    on
        QueryBuilder<
          SyncChapterAliasGlitch,
          SyncChapterAliasGlitch,
          QFilterCondition
        > {
  QueryBuilder<
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
    QAfterFilterCondition
  >
  chapterClientIdEqualTo(int value) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.equalTo(property: r'chapterClientId', value: value),
      );
    });
  }

  QueryBuilder<
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
    QAfterFilterCondition
  >
  chapterClientIdGreaterThan(int value, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.greaterThan(
          include: include,
          property: r'chapterClientId',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
    QAfterFilterCondition
  >
  chapterClientIdLessThan(int value, {bool include = false}) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.lessThan(
          include: include,
          property: r'chapterClientId',
          value: value,
        ),
      );
    });
  }

  QueryBuilder<
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
    QAfterFilterCondition
  >
  chapterClientIdBetween(
    int lower,
    int upper, {
    bool includeLower = true,
    bool includeUpper = true,
  }) {
    return QueryBuilder.apply(this, (query) {
      return query.addFilterCondition(
        FilterCondition.between(
          property: r'chapterClientId',
          lower: lower,
          includeLower: includeLower,
          upper: upper,
          includeUpper: includeUpper,
        ),
      );
    });
  }

  QueryBuilder<
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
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
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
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
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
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
    SyncChapterAliasGlitch,
    SyncChapterAliasGlitch,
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
}

extension SyncChapterAliasGlitchQueryObject
    on
        QueryBuilder<
          SyncChapterAliasGlitch,
          SyncChapterAliasGlitch,
          QFilterCondition
        > {}

extension SyncChapterAliasGlitchQueryLinks
    on
        QueryBuilder<
          SyncChapterAliasGlitch,
          SyncChapterAliasGlitch,
          QFilterCondition
        > {}

extension SyncChapterAliasGlitchQuerySortBy
    on QueryBuilder<SyncChapterAliasGlitch, SyncChapterAliasGlitch, QSortBy> {
  QueryBuilder<SyncChapterAliasGlitch, SyncChapterAliasGlitch, QAfterSortBy>
  sortByChapterClientId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'chapterClientId', Sort.asc);
    });
  }

  QueryBuilder<SyncChapterAliasGlitch, SyncChapterAliasGlitch, QAfterSortBy>
  sortByChapterClientIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'chapterClientId', Sort.desc);
    });
  }
}

extension SyncChapterAliasGlitchQuerySortThenBy
    on
        QueryBuilder<
          SyncChapterAliasGlitch,
          SyncChapterAliasGlitch,
          QSortThenBy
        > {
  QueryBuilder<SyncChapterAliasGlitch, SyncChapterAliasGlitch, QAfterSortBy>
  thenByChapterClientId() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'chapterClientId', Sort.asc);
    });
  }

  QueryBuilder<SyncChapterAliasGlitch, SyncChapterAliasGlitch, QAfterSortBy>
  thenByChapterClientIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'chapterClientId', Sort.desc);
    });
  }

  QueryBuilder<SyncChapterAliasGlitch, SyncChapterAliasGlitch, QAfterSortBy>
  thenById() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.asc);
    });
  }

  QueryBuilder<SyncChapterAliasGlitch, SyncChapterAliasGlitch, QAfterSortBy>
  thenByIdDesc() {
    return QueryBuilder.apply(this, (query) {
      return query.addSortBy(r'id', Sort.desc);
    });
  }
}

extension SyncChapterAliasGlitchQueryWhereDistinct
    on QueryBuilder<SyncChapterAliasGlitch, SyncChapterAliasGlitch, QDistinct> {
  QueryBuilder<SyncChapterAliasGlitch, SyncChapterAliasGlitch, QDistinct>
  distinctByChapterClientId() {
    return QueryBuilder.apply(this, (query) {
      return query.addDistinctBy(r'chapterClientId');
    });
  }
}

extension SyncChapterAliasGlitchQueryProperty
    on
        QueryBuilder<
          SyncChapterAliasGlitch,
          SyncChapterAliasGlitch,
          QQueryProperty
        > {
  QueryBuilder<SyncChapterAliasGlitch, int, QQueryOperations> idProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'id');
    });
  }

  QueryBuilder<SyncChapterAliasGlitch, int, QQueryOperations>
  chapterClientIdProperty() {
    return QueryBuilder.apply(this, (query) {
      return query.addPropertyName(r'chapterClientId');
    });
  }
}
