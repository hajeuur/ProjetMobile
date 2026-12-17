/// Validateurs de formulaires et normalisation d'e-mail en français.
class AuthValidators {
  AuthValidators._();

  static const int minPasswordLength = 8;

  static final RegExp _emailPattern = RegExp(
    r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
  );

  static String normalizeEmail(String email) => email.trim().toLowerCase();

  static String? name(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Le nom est obligatoire.';
    if (v.length < 2) return 'Le nom doit contenir au moins 2 caractères.';
    return null;
  }

  static String? email(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return "L'adresse e-mail est obligatoire.";
    if (!_emailPattern.hasMatch(v)) return 'Adresse e-mail invalide.';
    return null;
  }

  static String? passwordRequired(String? value) {
    if (value == null || value.isEmpty) {
      return 'Le mot de passe est obligatoire.';
    }
    return null;
  }

  static String? newPassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Le mot de passe est obligatoire.';
    }
    if (value.length < minPasswordLength) {
      return 'Le mot de passe doit contenir au moins $minPasswordLength caractères.';
    }
    return null;
  }

  static String? confirmPassword(String? value, String password) {
    if (value == null || value.isEmpty) {
      return 'Veuillez confirmer le mot de passe.';
    }
    if (value != password) {
      return 'Les mots de passe ne correspondent pas.';
    }
    return null;
  }

  static double? parseCalories(String? value) {
    if (value == null) return null;
    final cleaned = value.trim().replaceAll(',', '.');
    if (cleaned.isEmpty) return null;
    return double.tryParse(cleaned);
  }

  static String? calorieTarget(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return "L'objectif calorique est obligatoire.";
    final parsed = parseCalories(v);
    if (parsed == null || parsed < 500 || parsed > 10000) {
      return 'Objectif calorique invalide (500 à 10000 kcal).';
    }
    return null;
  }
}
