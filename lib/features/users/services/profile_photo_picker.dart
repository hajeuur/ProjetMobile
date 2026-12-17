import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// Source de photo de profil.
enum ProfilePhotoSource { frontCamera, gallery }

/// Abstraction de sélection de photo de profil pour permettre les tests sans appareil.
abstract interface class ProfilePhotoPicker {
  bool get supportsCamera;
  Future<String?> pickPhoto(ProfilePhotoSource source);
}

/// Implémentation réelle utilisant `image_picker` (caméra frontale ou galerie)
/// et copiant l'image dans le dossier local de l'application.
class DeviceProfilePhotoPicker implements ProfilePhotoPicker {
  DeviceProfilePhotoPicker({ImagePicker? picker})
      : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  bool get supportsCamera => _picker.supportsImageSource(ImageSource.camera);

  @override
  Future<String?> pickPhoto(ProfilePhotoSource source) async {
    final imageSource = switch (source) {
      ProfilePhotoSource.frontCamera => ImageSource.camera,
      ProfilePhotoSource.gallery => ImageSource.gallery,
    };
    final file = await _picker.pickImage(
      source: imageSource,
      preferredCameraDevice: CameraDevice.front,
      maxWidth: 1024,
      imageQuality: 85,
    );
    if (file == null) return null;

    final docsDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${docsDir.path}${Platform.pathSeparator}profile_photos');
    await dir.create(recursive: true);
    final dot = file.name.lastIndexOf('.');
    final ext = dot >= 0 ? file.name.substring(dot) : '.jpg';
    final target =
        '${dir.path}${Platform.pathSeparator}avatar_${DateTime.now().millisecondsSinceEpoch}$ext';
    await file.saveTo(target);
    return target;
  }
}

/// Faux sélecteur de photo en mémoire pour les tests sans caméra ni galerie.
class FakeProfilePhotoPicker implements ProfilePhotoPicker {
  FakeProfilePhotoPicker({
    this.supportsCamera = true,
    this.nextPath,
  });

  @override
  final bool supportsCamera;

  String? nextPath;
  ProfilePhotoSource? lastSource;

  @override
  Future<String?> pickPhoto(ProfilePhotoSource source) async {
    lastSource = source;
    return nextPath;
  }
}
