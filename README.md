# BloodSenz starter: Firebase auth, Google Sign-In, report scanning and explainable analysis

This is an integration starter, not a production-ready medical product. Merge the `lib/` folder into your existing Flutter project. Keep your existing `lib/firebase_options.dart` and ensure `main.dart` initializes Firebase as it already does in your project.

## Included
- Firebase email/password sign-in and sign-up
- Google Sign-In through Firebase Authentication
- Sign-out from Firebase and Google
- Camera/gallery image selection
- On-device Google ML Kit Latin text recognition
- Prototype parser for report rows containing a result and two numeric reference bounds
- Explainable result cards showing extracted value, parsed reference range, below/within/above status, reasoning, and the original source line

## Install dependencies
From your existing Flutter project root, run:

```cmd
flutter pub add firebase_core firebase_auth google_sign_in cloud_firestore image_picker google_mlkit_text_recognition
flutter pub get
```

Merge this bundle's `lib/` directory into your project. Do not overwrite your existing `lib/firebase_options.dart`. Keep your app's current Firebase initialization.

## Enable Google Sign-In
1. Open Firebase Console → Authentication → Sign-in method.
2. Enable **Google** and save.
3. Open Project settings → Your apps → Android app and register the SHA-1 fingerprint for your debug/release signing key as appropriate.
4. Ensure the Android package name matches your Firebase Android app (`com.bloodsenz.app` for the described project).
5. Download/refresh `google-services.json` if Firebase instructs you to, and place it in `android/app/`.
6. If Google sign-in fails, run `cd android && gradlew signingReport` (from CMD: `gradlew signingReport`) to find the debug SHA-1, register it in Firebase, then retry after a clean rebuild.

## Build and run
```cmd
flutter clean
flutter pub get
flutter analyze
flutter run
```

## How explainable analysis works
This starter uses deterministic, inspectable rules rather than an LLM making medical decisions. For each simple row that the parser recognizes, the app shows the extracted value, the reference interval parsed from that same line, the resulting status, a short explanation, and the original source line. Always compare the result with the actual report.

## Important limitations
- Prototype parser only: it expects a simple row containing a value and two numeric reference bounds on the same line. Many lab report layouts will not parse correctly.
- OCR may misread values, decimal points, units, or ranges. Unparsed or ambiguous rows require manual verification; do not treat missing rows as normal.
- The status only compares a number with the range parsed by the prototype. It is not a diagnosis and does not account for age, sex, pregnancy, fasting status, medications, units conversion, or clinical context.
- Image reports only; no PDF OCR, report history, or cloud AI integration.
- Keep report images and extracted health data private. Do not upload them to an AI service without informed consent and a privacy/security review.
