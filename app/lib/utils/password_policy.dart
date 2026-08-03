const String passwordPolicyHelp =
    'Mínimo 8 caracteres, un número y un símbolo';

const String _passwordSpecialCharacters =
    r'''!@#$%^&*()_+-=[]{}|;:'",.<>/?\`~''';

String? validateStrongPassword(String? value) {
  final password = value ?? '';
  if (password.length < 8) {
    return 'La contraseña debe tener al menos 8 caracteres';
  }
  if (!password.contains(RegExp(r'[0-9]'))) {
    return 'La contraseña debe incluir al menos un número';
  }
  if (!password.split('').any(_passwordSpecialCharacters.contains)) {
    return 'La contraseña debe incluir al menos un carácter especial';
  }
  return null;
}
