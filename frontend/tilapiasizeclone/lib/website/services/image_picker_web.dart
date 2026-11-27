import 'dart:async';
import 'dart:html' as html;
import 'dart:typed_data';

import 'image_selection.dart';

const _maxImageBytes = 10 * 1024 * 1024;
const _supportedExtensions = {'.jpg', '.jpeg', '.png', '.webp', '.bmp'};

Future<PickedWebImage?> pickWebImage() async {
  final input = html.FileUploadInputElement()
    ..accept = 'image/jpeg,image/png,image/webp,image/bmp';
  final selectedFile = Completer<html.File?>();
  input.onChange.listen((_) {
    if (!selectedFile.isCompleted) {
      selectedFile.complete(
        input.files?.isNotEmpty == true ? input.files!.first : null,
      );
    }
  });
  input.click();
  final file = await selectedFile.future;
  if (file == null) return null;

  final extension = file.name.contains('.')
      ? '.${file.name.split('.').last}'.toLowerCase()
      : '';
  if (!_supportedExtensions.contains(extension)) {
    throw const FormatException('Choose a JPG, PNG, WebP, or BMP image.');
  }
  if (file.size > _maxImageBytes) {
    throw const FormatException('Choose an image smaller than 10 MB.');
  }

  final reader = html.FileReader();
  final readComplete = reader.onLoadEnd.first;
  reader.readAsArrayBuffer(file);
  await readComplete;
  if (reader.error != null) {
    throw const FormatException('The selected image could not be read.');
  }
  final result = reader.result;
  final bytes = switch (result) {
    ByteBuffer buffer => buffer.asUint8List(),
    Uint8List value => value,
    _ => null,
  };
  if (bytes == null) return null;
  return PickedWebImage(name: file.name, bytes: bytes);
}
