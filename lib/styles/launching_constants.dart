import 'package:flutter/material.dart';

TextStyle launchingTextStyle = const TextStyle(color: Color(0xFF5288DA), fontSize: 25, fontWeight: FontWeight.bold);

Container mainLaunchingLogo(double width, double height) {
  return Container(
    width: width * 0.75,
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 100, height: 100, decoration: BoxDecoration(color: const Color(0xFF106DB4), borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.push_pin_rounded, size: 70, color: Colors.white)),
      const SizedBox(height: 16),
      Text('Noticeboard V2', style: launchingTextStyle),
    ]),
  );
}
