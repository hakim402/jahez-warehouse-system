import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // Decorative loops should not keep navigation tests waiting to settle.
  // Animation tests explicitly opt back into motion when exercising it.
  setUp(() {
    // Leave pure API tests' real local HTTP transport untouched.
    if (BindingBase.debugBindingType() == null) {
      return;
    }
    TestWidgetsFlutterBinding
        .instance
        .platformDispatcher
        .accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
  });
  await testMain();
}
