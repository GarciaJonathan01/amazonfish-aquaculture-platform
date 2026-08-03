import 'package:image_picker/image_picker.dart';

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
