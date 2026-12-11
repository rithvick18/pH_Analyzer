import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'diagnostics.dart';

class InterruptedPhoto {
  const InterruptedPhoto({required this.isRf, this.path});

  final bool isRf;
  final String? path;
}

class MeasurementPhotoPicker {
  static Future<File> _rfRequestFile() async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}/pending_rf_photo');
  }

  static Future<XFile?> pickChromatogram(ImageSource source) async {
    final picker = ImagePicker();
    if (!Platform.isAndroid) return picker.pickImage(source: source);

    final request = await _rfRequestFile();
    await request.parent.create(recursive: true);
    await request.writeAsString('rf', flush: true);
    try {
      return await picker.pickImage(source: source);
    } finally {
      await _clear(request);
    }
  }

  /// Android exposes one app-wide recovery response for all ImagePicker callers.
  static Future<InterruptedPhoto?> recover() async {
    if (!Platform.isAndroid) return null;
    File? request;
    var isRf = false;
    try {
      request = await _rfRequestFile();
      isRf = await request.exists();
    } catch (error) {
      Diagnostics.record('photo mode recovery', error);
    }

    try {
      final response = await ImagePicker().retrieveLostData();
      if (response.isEmpty) return null;
      final files = response.files;
      return InterruptedPhoto(
        isRf: isRf,
        path: files == null || files.isEmpty ? null : files.first.path,
      );
    } catch (error) {
      Diagnostics.record('photo recovery', error);
      return InterruptedPhoto(isRf: isRf);
    } finally {
      if (request != null) await _clear(request);
    }
  }

  static Future<void> _clear(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (error) {
      Diagnostics.record('photo mode cleanup', error);
    }
  }
}
