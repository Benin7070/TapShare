import 'package:equatable/equatable.dart';

/// Represents a file shared via OS Share Sheet (Intent / Extension).
class SharedFile extends Equatable {
  final String path;
  final String? contentUri;
  final String name;
  final int size;
  final String? mimeType;

  const SharedFile({
    required this.path,
    this.contentUri,
    required this.name,
    required this.size,
    this.mimeType,
  });

  @override
  List<Object?> get props => [path, contentUri, name, size, mimeType];
}
