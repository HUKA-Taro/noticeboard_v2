import 'package:flutter/material.dart';
import 'package:noticeboard/global/global_functions.dart';
import '../shared/app_theme.dart';

var globalLightBlueColor = Color(0xFFedf4ff);
var globalWhiteColor = Colors.white;
var globalBlueColor = Color(0xFF5288da);

Divider mainFilterDivider = Divider(height: 10.0, thickness: 0.2);

Divider filterDivider = Divider(thickness: 0.2, height: 7.0);

Divider categoryDivider = Divider(height: 20.0, thickness: 0.2);

CircleAvatar selectedCategoryIndicator(BuildContext context) => CircleAvatar(
      radius: 5.0,
      backgroundColor: context.colors.primary,
    );

Text clearAllHeading = Text(
  'Clear all',
  style: TextStyle(
    fontSize: 12.0,
    fontWeight: FontWeight.w400,
    color: globalBlueColor,
  ),
);

Text selectFiltersHeading = Text(
  'Select Filters',
  style: TextStyle(fontWeight: FontWeight.w400, fontSize: 16.0),
);

Text resetDate = Text(
  'Reset Date filter',
  style: TextStyle(color: Colors.grey[500]),
);

Text dateHeading = Text('Date', style: TextStyle(fontSize: 14));

TextStyle dateTxtStyle = TextStyle(color: globalBlueColor);

TextStyle applyBtnTxtStyle = TextStyle(
  color: Colors.white,
  fontSize: 16.0,
  fontWeight: FontWeight.w400,
);

Center buildApplyContainer() {
  return Center(child: Text('Apply', style: applyBtnTxtStyle));
}

Center buildLoadingFilters() {
  return Center(child: spinner());
}
