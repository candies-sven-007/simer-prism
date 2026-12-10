import 'package:flutter/material.dart';

String _normalizeFlagIso(String countryCode) {
  final iso = countryCode.trim().toLowerCase();
  if (iso == 'uk') return 'gb';
  return iso;
}

class CountryFlagCircle extends StatelessWidget {
  final String countryCode;
  final double size;

  const CountryFlagCircle({super.key, required this.countryCode, this.size = 38});

  @override
  Widget build(BuildContext context) {
    final iso = _normalizeFlagIso(countryCode);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFFF2F4F7),
        border: Border.all(color: Colors.black.withValues(alpha: 0.08), width: 1),
      ),
      child: ClipOval(
        child: iso.isEmpty
            ? Icon(Icons.sim_card_outlined, size: size * 0.52, color: const Color(0xFF007AFF))
            : Image.asset(
                'assets/flags/flag-$iso.webp',
                width: size,
                height: size,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, __, ___) =>
                    Icon(Icons.sim_card_outlined, size: size * 0.52, color: const Color(0xFF007AFF)),
              ),
      ),
    );
  }
}

class CountryFlagSquircle extends StatelessWidget {
  final String countryCode;
  final double size;

  const CountryFlagSquircle({super.key, required this.countryCode, this.size = 42});

  @override
  Widget build(BuildContext context) {
    final iso = _normalizeFlagIso(countryCode);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFFF2F4F7),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: Colors.black.withValues(alpha: 0.07), width: 1),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: iso.isEmpty
            ? Icon(Icons.sim_card_outlined, size: size * 0.52, color: const Color(0xFF007AFF))
            : Image.asset(
                'assets/flags/flag-$iso.webp',
                width: size,
                height: size,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, __, ___) =>
                    Icon(Icons.sim_card_outlined, size: size * 0.52, color: const Color(0xFF007AFF)),
              ),
      ),
    );
  }
}
