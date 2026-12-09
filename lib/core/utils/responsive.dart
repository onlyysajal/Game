import 'package:flutter/material.dart';

/// Device breakpoint classes for multi-device responsive layouts.
enum DeviceClass {
  compactPhone,
  phone,
  tablet,
  desktop,
}

/// Computed layout metrics adapted to phones, foldables, tablets, and desktop windows.
class ResponsiveMetrics {
  const ResponsiveMetrics({
    required this.deviceClass,
    required this.size,
    required this.isLandscape,
    required this.useSideHud,
    required this.horizontalPadding,
    required this.gridColumns,
  });

  final DeviceClass deviceClass;
  final Size size;
  final bool isLandscape;
  final bool useSideHud;
  final double horizontalPadding;
  final int gridColumns;

  static ResponsiveMetrics of(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = size.width;
    final height = size.height;
    final isLandscape = width > height;

    final DeviceClass deviceClass;
    if (width < 380) {
      deviceClass = DeviceClass.compactPhone;
    } else if (width < 640) {
      deviceClass = DeviceClass.phone;
    } else if (width < 1024) {
      deviceClass = DeviceClass.tablet;
    } else {
      deviceClass = DeviceClass.desktop;
    }

    // Use a side HUD when width is generous or on landscape mobile/tablet screens
    // where vertical height is constrained relative to width.
    final useSideHud = width >= 760 || (isLandscape && width >= 560 && height < 620);

    final double horizontalPadding;
    switch (deviceClass) {
      case DeviceClass.compactPhone:
        horizontalPadding = 12;
      case DeviceClass.phone:
        horizontalPadding = 16;
      case DeviceClass.tablet:
        horizontalPadding = 24;
      case DeviceClass.desktop:
        horizontalPadding = 32;
    }

    final int gridColumns;
    if (width >= 1060) {
      gridColumns = 3;
    } else if (width >= 600) {
      gridColumns = 2;
    } else {
      gridColumns = 1;
    }

    return ResponsiveMetrics(
      deviceClass: deviceClass,
      size: size,
      isLandscape: isLandscape,
      useSideHud: useSideHud,
      horizontalPadding: horizontalPadding,
      gridColumns: gridColumns,
    );
  }
}
