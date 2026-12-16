/// Preset filter yang dapat diterapkan pada halaman dokumen hasil scan.
enum ScanFilter {
  original('Original'),
  magicColor('Magic Color'),
  grayscale('Grayscale'),
  blackAndWhite('Hitam Putih');

  const ScanFilter(this.label);

  /// Label yang ditampilkan di antarmuka pengguna.
  final String label;

  static ScanFilter fromName(String? value) {
    return ScanFilter.values.firstWhere(
      (f) => f.name == value,
      orElse: () => ScanFilter.original,
    );
  }
}

/// Representasi satu halaman dalam dokumen hasil pindaian.
class ScannedPage {
  const ScannedPage({
    required this.id,
    required this.imagePath,
    required this.filter,
    required this.createdAt,
  });

  final String id;
  final String imagePath;
  final ScanFilter filter;
  final DateTime createdAt;

  ScannedPage copyWith({
    String? id,
    String? imagePath,
    ScanFilter? filter,
    DateTime? createdAt,
  }) {
    return ScannedPage(
      id: id ?? this.id,
      imagePath: imagePath ?? this.imagePath,
      filter: filter ?? this.filter,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'imagePath': imagePath,
        'filter': filter.name,
        'createdAt': createdAt.toIso8601String(),
      };

  factory ScannedPage.fromJson(Map<String, dynamic> json) {
    return ScannedPage(
      id: json['id'] as String,
      imagePath: json['imagePath'] as String,
      filter: ScanFilter.fromName(json['filter'] as String?),
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}

/// Representasi dokumen pindaian yang dapat berisi satu atau banyak halaman.
class ScannedDocument {
  const ScannedDocument({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    required this.pages,
  });

  final String id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<ScannedPage> pages;

  ScannedDocument copyWith({
    String? id,
    String? title,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<ScannedPage>? pages,
  }) {
    return ScannedDocument(
      id: id ?? this.id,
      title: title ?? this.title,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      pages: pages ?? this.pages,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'pages': pages.map((p) => p.toJson()).toList(),
      };

  factory ScannedDocument.fromJson(Map<String, dynamic> json) {
    final rawPages = json['pages'] as List<dynamic>? ?? const [];
    return ScannedDocument(
      id: json['id'] as String,
      title: json['title'] as String? ?? 'Dokumen',
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.now(),
      pages: rawPages
          .whereType<Map<String, dynamic>>()
          .map(ScannedPage.fromJson)
          .toList(),
    );
  }
}
