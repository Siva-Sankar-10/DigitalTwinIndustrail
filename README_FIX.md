TwinGuard Edge Flutter analyzer fix patch

Copy the frontend folder from this ZIP into:
C:\Users\shiva\Documents\TwinGuard_Edge
Allow these seven Dart files to overwrite their matching files.

Fixes:
- Resolves BuildContext scope errors in DeviceCard and FindingCard.
- Adds const constructors to immutable widgets flagged by analyzer.
- Replaces deprecated DropdownButtonFormField.value with initialValue.

No backend files, .env, keys, or database files are included.

After copying, run from the frontend directory:
flutter analyze
flutter test
flutter build web --release
