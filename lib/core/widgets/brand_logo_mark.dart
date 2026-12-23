import 'package:flutter/material.dart';

/// Studio-lit 3D brand emblem rendered from Blender (`assets/brand/logo_3d_*.webp`).
class BrandLogoMark extends StatelessWidget {
  const BrandLogoMark({
    required this.isPartner,
    super.key,
    this.size = 64,
    this.showFrame = true,
  });

  const BrandLogoMark.customer({
    super.key,
    this.size = 64,
    this.showFrame = true,
  }) : isPartner = false;

  const BrandLogoMark.partner({
    super.key,
    this.size = 64,
    this.showFrame = true,
  }) : isPartner = true;

  final bool isPartner;
  final double size;
  final bool showFrame;

  static const String customerAsset = 'assets/brand/logo_3d_customer.webp';
  static const String partnerAsset = 'assets/brand/logo_3d_partner.webp';

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: isPartner ? 'Logo SmartBarber Partner' : 'Logo Geges SmartBarber',
      image: true,
      child: Image.asset(
        isPartner ? partnerAsset : customerAsset,
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        isAntiAlias: true,
        excludeFromSemantics: true,
      ),
    );
  }
}
