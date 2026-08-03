import 'package:image_picker/image_picker.dart';

String normalizePaymentEvidenceFilename(String? value) {
  final withoutControlCharacters =
      (value ?? '').replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
  final normalizedSeparators = withoutControlCharacters.replaceAll(r'\', '/');
  final filename = normalizedSeparators.split('/').last.trim();
  if (filename.isEmpty || filename == '.' || filename == '..') {
    return 'evidencia';
  }
  return filename;
}

abstract class PaymentEvidencePicker {
  Future<XFile?> pickFromGallery();
}

class GalleryPaymentEvidencePicker implements PaymentEvidencePicker {
  GalleryPaymentEvidencePicker({ImagePicker? picker})
      : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<XFile?> pickFromGallery() {
    return _picker.pickImage(source: ImageSource.gallery);
  }
}
