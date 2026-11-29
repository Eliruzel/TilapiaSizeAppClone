import 'package:image_picker/image_picker.dart';

import 'image_selection.dart';

Future<PickedWebImage?> pickWebImage() async {
  final file = await ImagePicker().pickImage(source: ImageSource.gallery);
  if (file == null) return null;
  if (await file.length() > 10 * 1024 * 1024) {
    throw const FormatException('Choose an image smaller than 10 MB.');
  }
  return PickedWebImage(name: file.name, bytes: await file.readAsBytes());
}

void Function() listenForImageDrops(bool Function(double, double) inside, void Function(Future<PickedWebImage?>) receive) => () {};
