class RoomGif {
  const RoomGif({
    required this.id,
    required this.previewUrl,
    required this.url,
    required this.width,
    required this.height,
    this.title = '',
    this.stillUrl,
  });

  final String id;
  final String previewUrl;
  final String url;
  final int? width;
  final int? height;
  final String title;
  final String? stillUrl;
}
