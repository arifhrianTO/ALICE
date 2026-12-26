import 'package:material_ui/material_ui.dart';

import '../core/colors.dart';

/// Avatar: foto pengguna kalau ada, kalau tidak lingkaran ungu muda
/// dengan ikon orang. Kalau foto gagal dimuat, ikon tetap terlihat.
class DefaultAvatar extends StatelessWidget {
  final double radius;
  final String? photoUrl;
  const DefaultAvatar({super.key, required this.radius, this.photoUrl});

  @override
  Widget build(BuildContext context) {
    final url = photoUrl;
    final hasPhoto = url != null && url.isNotEmpty;
    return CircleAvatar(
      radius: radius,
      backgroundColor: kLightPurple,
      foregroundImage: hasPhoto ? NetworkImage(url) : null,
      onForegroundImageError: hasPhoto ? (_, _) {} : null,
      child: Icon(Icons.person, size: radius * 1.3, color: kDarkPurple),
    );
  }
}