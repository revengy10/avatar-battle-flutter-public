import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get_it/get_it.dart';

import 'package:image_picker/image_picker.dart';
import 'package:injectable/injectable.dart';
import 'injection.config.dart';

final getIt = GetIt.instance;

@module
abstract class RegisterModule {
  @singleton
  ImagePicker get imagePicker => ImagePicker();

  @singleton
  FlutterSecureStorage get secureStorage => const FlutterSecureStorage();
}

@InjectableInit(
  initializerName: r'$initGetIt', // default
  preferRelativeImports: true, // default
  asExtension: false, // default
)
void configureDependencies() {
  $initGetIt(getIt);
}
