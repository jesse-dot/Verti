import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// A video chosen for upload.
class PickedVideo {
  const PickedVideo({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

/// Injectable video picker so the upload screen is testable.
abstract class VideoPicker {
  Future<PickedVideo?> pick();
}

/// Platform picker backed by `file_picker` (web, desktop, mobile).
class FilePickerVideoPicker implements VideoPicker {
  const FilePickerVideoPicker();

  @override
  Future<PickedVideo?> pick() async {
    final PlatformFile? file = await FilePicker.pickFile(type: FileType.video);
    if (file == null) return null;
    return PickedVideo(name: file.name, bytes: await file.readAsBytes());
  }
}
