/// A freely-licensed mosque photo (Wikimedia Commons), with the
/// attribution required by its licence.
class MosqueImage {
  final String url;
  final String? attribution;
  final String? license;
  final String? sourcePageUrl;

  const MosqueImage({
    required this.url,
    this.attribution,
    this.license,
    this.sourcePageUrl,
  });

  String get creditLabel {
    final parts = <String>[
      if (attribution != null && attribution!.trim().isNotEmpty)
        attribution!.trim(),
      if (license != null && license!.trim().isNotEmpty) license!.trim(),
      'Wikimedia Commons',
    ];
    return parts.join(' · ');
  }

  Map<String, dynamic> toJson() => {
        'url': url,
        'attribution': attribution,
        'license': license,
        'sourcePageUrl': sourcePageUrl,
      };

  factory MosqueImage.fromJson(Map<String, dynamic> json) => MosqueImage(
        url: json['url'] as String,
        attribution: json['attribution'] as String?,
        license: json['license'] as String?,
        sourcePageUrl: json['sourcePageUrl'] as String?,
      );

  @override
  bool operator ==(Object other) =>
      other is MosqueImage &&
      other.url == url &&
      other.attribution == attribution &&
      other.license == license &&
      other.sourcePageUrl == sourcePageUrl;

  @override
  int get hashCode => Object.hash(url, attribution, license, sourcePageUrl);
}
