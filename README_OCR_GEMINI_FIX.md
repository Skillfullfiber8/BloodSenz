# BloodSenz OCR parser + Gemini update

This archive is based on the project ZIP you supplied. It updates the OCR parser to support rows whose result and reference interval are split across up to three adjacent OCR lines, and changes the Gemini model identifier to `gemini-2.5-flash`.

## Apply
1. Back up your current project.
2. Extract this archive.
3. Copy the included `BloodSenz/lib` files into your project, reviewing/merging existing files if prompted. Keep your own `lib/firebase_options.dart` if it has your current Firebase project configuration.
4. From the project root run:
   `flutter pub get`
   `flutter analyze`
   `flutter run`

## Important
- The parser is conservative and still requires a recognizable numeric result plus an explicit lower-upper range. It may not parse every lab report layout.
- Check every extracted value, unit, reference interval, and source line against the original report before requesting a Gemini explanation.
- Gemini explanations are informational only, not a diagnosis.
- App Check debug provider is development-only. Do not ship it in a production build.
- This ZIP was edited from source, but was not compiled against your local Android/Firebase environment in this session.
