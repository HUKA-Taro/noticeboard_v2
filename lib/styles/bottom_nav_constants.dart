import 'package:flutter/material.dart';

var globalBlueColor = Color(0xFF5288da);
var globalWhiteColor = Colors.white;

BottomNavigationBarItem instituteNoticesBottomItem = BottomNavigationBarItem(
  icon: Icon(Icons.account_balance),
  label: 'Institute Notices',
);

BottomNavigationBarItem placementInternshipBottomItem = BottomNavigationBarItem(
  icon: Icon(Icons.school),
  label: 'Placement & Internship',
);

BottomNavigationBarItem peopleSearchBottomItem = BottomNavigationBarItem(
  icon: Icon(Icons.groups_rounded, size: 26, semanticLabel: 'People Search'),
  label: 'People',
  tooltip: 'People Search',
);

TextStyle fixedBottomItemTextStyle = TextStyle(
  fontSize: 10.0,
  fontWeight: FontWeight.w600,
);
