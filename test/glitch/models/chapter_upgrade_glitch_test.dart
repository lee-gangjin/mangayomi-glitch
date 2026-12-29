// ignore_for_file: invalid_use_of_protected_member

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:mangayomi/eval/model/m_chapter.dart';
import 'package:mangayomi/glitch/models/source_read_progress_glitch.dart';
import 'package:mangayomi/models/chapter.dart';
import 'package:mangayomi/models/manga.dart';

void main() {
  test(
    '0.9.680 DB upgrades without losing chapter fields or read state',
    () async {
      await Isar.initializeIsarCore(download: true);
      final directory = Directory.systemTemp.createTempSync('chapter-upgrade-');
      final properties = {
        for (final entry in ChapterSchema.properties.entries)
          if (entry.key != 'readUpdatedAtGlitch')
            entry.key: PropertySchema(
              id: entry.value.id > 12 ? entry.value.id - 1 : entry.value.id,
              name: entry.key,
              type: entry.value.type,
            ),
      };
      final legacy = CollectionSchema<Chapter>(
        id: ChapterSchema.id,
        name: ChapterSchema.name,
        properties: properties,
        estimateSize: (object, offsets, _) => offsets.last + 4096,
        serialize: (object, writer, offsets, _) {
          final values = {...object.toJson(), 'dateUpload': object.dateUpload};
          for (final property in properties.values) {
            final offset = offsets[property.id];
            final value = values[property.name];
            switch (property.type) {
              case IsarType.string:
                writer.writeString(offset, value as String?);
              case IsarType.long:
                writer.writeLong(offset, value as int?);
              case IsarType.bool:
                writer.writeBool(offset, value as bool?);
              default:
                throw StateError('Unexpected legacy property');
            }
          }
        },
        deserialize: (_, _, _, _) => throw UnimplementedError(),
        deserializeProp: <P>(_, _, _, _) => throw UnimplementedError(),
        idName: ChapterSchema.idName,
        indexes: ChapterSchema.indexes,
        links: ChapterSchema.links,
        embeddedSchemas: ChapterSchema.embeddedSchemas,
        getId: ChapterSchema.getId,
        getLinks: ChapterSchema.getLinks,
        attach: ChapterSchema.attach,
        version: ChapterSchema.version,
      );
      var database = await Isar.open([
        legacy,
        MangaSchema,
      ], directory: directory.path);
      final old = Chapter(
        id: 17,
        mangaId: 21,
        name: 'Legacy chapter',
        dateUpload: '1700000000000',
        isRead: true,
        lastPageRead: '8',
        isBookmarked: true,
        scanlator: 'Example',
        thumbnailUrl: '/cover',
        updatedAt: 2000,
        url: '/chapter/17',
      );
      try {
        await database.writeTxn(() => database.chapters.put(old));
        await database.close();
        database = await Isar.open([
          ChapterSchema,
          MangaSchema,
        ], directory: directory.path);
        final upgraded = (await database.chapters.get(17))!;
        expect(upgraded.toJson(), old.toJson());
        expect(upgraded.dateUpload, old.dateUpload);
        expect(upgraded.readUpdatedAtGlitch, isNull);
        expect(
          applySourceReadProgressGlitch(
            upgraded,
            MChapter(isRead: false, lastPageRead: '2', readAt: '2000'),
          ),
          isFalse,
        );
        final metadata = Chapter.fromJson(upgraded.toJson())..updatedAt = 9000;
        stampChapterReadGlitch(metadata, upgraded);
        await database.writeTxn(() => database.chapters.put(metadata));
        expect((await database.chapters.get(17))!.readUpdatedAtGlitch, 2000);
        expect(
          applySourceReadProgressGlitch(
            metadata,
            MChapter(isRead: false, lastPageRead: '3', readAt: '3000'),
          ),
          isTrue,
        );
        await database.writeTxn(() => database.chapters.put(metadata));
        expect((await database.chapters.get(17))!.lastPageRead, '3');
      } finally {
        await database.close(deleteFromDisk: true);
        directory.deleteSync(recursive: true);
      }
    },
  );
}
