// Stable keys are stored in profile.json and shared by the optional sync service.
enum Palette {
  light('سَكِينة الفاتح', false, 0xfff6f4ed, 0xfffffdf8, 0xff105953, 0xff093031, 0xffebcf93),
  dark('سَكِينة الداكن', true, 0xff0a1c1d, 0xff102623, 0xff95d8c6, 0xff093031, 0xffebcf93),
  white('أبيض', false, 0xffffffff, 0xfff6f7fa, 0xff254e77, 0xff132e47, 0xffd9ebff),
  black('أسود', true, 0xff000000, 0xff121212, 0xffedce95, 0xff050505, 0xffffdfaa),
  navy('كحلي', true, 0xff091426, 0xff12213a, 0xffa2ceff, 0xff081535, 0xffbfdeff),
  sand('رملي', false, 0xfff6ead8, 0xfffff8ec, 0xff844321, 0xff402510, 0xffffdfb7),
  lavender('لافندر', false, 0xfff2edfb, 0xfffcfaff, 0xff674499, 0xff291545, 0xffe9d5ff),
  emerald('زمردي', false, 0xffe2f2e9, 0xfff6fff9, 0xff006348, 0xff00382b, 0xffbcffdb);

  const Palette(this.label, this.darkMode, this.canvas, this.surface,
      this.accent, this.shade, this.highlight);
  final String label;
  final bool darkMode;
  final int canvas, surface, accent, shade, highlight;

  static Palette resolve(Object? value, {bool systemDark = false}) =>
      value == 'system' && systemDark ? dark :
      values.firstWhere((p) => p.name == value, orElse: () => light);

  static bool valid(Object? key) =>
      key == 'system' || values.any((p) => p.name == key);
}
