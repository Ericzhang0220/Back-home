import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';

import 'app.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // Demo/review recordings on the Simulator only: lets Firebase *test* phone
  // numbers sign in without the reCAPTCHA web check. Real numbers still fail
  // with this on, and it is off unless built with --dart-define=DEMO_AUTH=true.
  if (const bool.fromEnvironment('DEMO_AUTH')) {
    await FirebaseAuth.instance.setSettings(
      appVerificationDisabledForTesting: true,
    );
  }
  runApp(const BackHomeApp());
}
