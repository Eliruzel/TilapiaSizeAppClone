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
  final change = input.onChange.listen((_) {
    if (!selectedFile.isCompleted) {
      selectedFile.complete(
        input.files?.isNotEmpty == true ? input.files!.first : null,
      );
    }
  });
  void cancel(html.Event _) {
    if (!selectedFile.isCompleted) selectedFile.complete(null);
  }
  input.addEventListener('cancel', cancel);
  input.style.display = 'none';
  html.document.body?.append(input);
  html.File? file;
  try {
    input.click();
    file = await selectedFile.future;
  } finally {
    change.cancel();
    input.removeEventListener('cancel', cancel);
    input.remove();
  }
  if (file == null) return null;

  return _readImage(file);
}

Future<PickedWebImage?> _readImage(html.File file) async {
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

void Function() listenForImageDrops(bool Function(double, double) inside, void Function(Future<PickedWebImage?>) receive) {
  bool accepts(html.MouseEvent event) =>
      inside(event.client.x.toDouble(), event.client.y.toDouble());
  final over = html.document.onDragOver.listen((event) {
    if (accepts(event)) event.preventDefault();
  });
  final drop = html.document.onDrop.listen((event) {
    if (!accepts(event)) return;
    event.preventDefault();
    final files = event.dataTransfer.files;
    if (files == null || files.isEmpty) return;
    receive(files.length == 1 ? _readImage(files.first) :
        Future<PickedWebImage?>.error(const FormatException('Drop one image at a time.')));
  });
  return () { over.cancel(); drop.cancel(); };
}
