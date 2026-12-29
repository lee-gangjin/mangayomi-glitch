class MChapter {
  // GLITCH
  bool? isRead;
  String? lastPageRead;
  String? readAt;

  String? name;

  String? url;

  String? dateUpload;

  String? scanlator;

  bool? isFiller;

  String? thumbnailUrl;

  String? description;

  /// video size
  String? downloadSize;

  /// video duration
  String? duration;

  MChapter({
    // GLITCH
    this.isRead,
    this.lastPageRead,
    this.readAt,
    this.name,
    this.url,
    this.dateUpload,
    this.scanlator,
    this.isFiller = false,
    this.thumbnailUrl,
    this.description,
    this.downloadSize,
    this.duration,
  });
  factory MChapter.fromJson(Map<String, dynamic> json) {
    return MChapter(
      // GLITCH
      isRead: json['isRead'] is bool ? json['isRead'] : null,
      lastPageRead: json['lastPageRead'] is String ? json['lastPageRead'] : json['lastPageRead'] == null ? null : '',
      readAt: json['readAt'] is String ? json['readAt'] : json['readAt'] == null ? null : '',
      name: json['name'],
      url: json['url'],
      dateUpload: json['dateUpload'],
      scanlator: json['scanlator'],
      isFiller: json['isFiller'] ?? false,
      thumbnailUrl: json['thumbnailUrl'],
      description: json['description'],
      downloadSize: json['downloadSize'],
      duration: json['duration'],
    );
  }
  Map<String, dynamic> toJson() => {
    // GLITCH
    'isRead': isRead,
    'lastPageRead': lastPageRead,
    'readAt': readAt,
    'name': name,
    'url': url,
    'dateUpload': dateUpload,
    'scanlator': scanlator,
    'isFiller': isFiller,
    'thumbnailUrl': thumbnailUrl,
    'description': description,
    'downloadSize': downloadSize,
    'duration': duration,
  };
}
