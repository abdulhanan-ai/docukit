# DocuKit — 100% Offline, Ad-Free Document & PDF Toolkit

**DocuKit** is a privacy-first, 100% offline Android utility built with **Flutter** for students and professionals who want a single, fast, ad-free app to scan notes into PDFs, compress large images, read PDFs, merge/split documents, and encrypt sensitive files with AES-256.

---

## Download

Get the latest Android APK from the [Releases page](https://github.com/abdulhanan-ai/docukit/releases/latest) — download the newest `DocuKit-v*.apk` listed there and install it on your phone. DocuKit works fully offline; no account and no internet connection are needed.

## Key Features

- **Scan & Convert Images to PDF:**
  - Pick multiple images from Gallery or capture directly via Camera.
  - Drag-and-drop page reordering and toggleable page margins.
  - Built-in **Document Scan Filters** (*Original*, *High-Contrast*, *B&W Crisp Scan*) running off the UI thread in Dart isolates (`compute()`).
- **Visual Image Compressor:**
  - Real-time **Before / After** file size progress bars and exact savings calculation (`% Saved` & recovered MB).
  - Adjustable quality slider (20%–95%), resolution presets (*Original*, *HD 1920px*, *Compact 1280px*), and output format toggle (*JPEG* / *PDF*).
- **In-App PDF Viewer:**
  - Smooth offline rendering via Android's native `PdfRenderer`, pinch-to-zoom (`InteractiveViewer`), swipe pagination, and 1-tap sharing.
- **Merge & Split PDF:**
  - Combine multiple PDFs in custom drag-and-drop order.
  - Extract any page range (`Start..End`) into a brand-new PDF.
- **AES-256 Password Protect:**
  - Encrypt any PDF locally with AES-256 bit password protection and password strength feedback.
- **Zero-Database Recent Files (`DocuKit_Output`):**
  - Directly scans the dedicated `DocuKit_Output` folder via `dart:io`, sorted newest-first, with search, rename, delete, and 1-tap Share.
- **Modern Adaptive UI:**
  - Sleek **Dark Slate-Navy** mode & warm **Clean Light** mode with persistent theme toggle, bento dashboard cards, tactile scale animations, and haptic feedback.
- **Open PDFs and images with DocuKit:** Open supported files directly from other apps using Android's "Open with" option.

---

## Privacy & Security Architecture

| Principle | Implementation |
|---|---|
| **Zero Internet Permission** | `AndroidManifest.xml` declares no `INTERNET` permission — data never leaves the device. |
| **Non-Destructive Processing** | Original user files are never overwritten; every output is saved as a unique file inside `DocuKit_Output`. |
| **Android 13/14+ Scoped Storage** | Uses modern Photo Picker & SAF (`image_picker`, `file_picker`, `share_plus`) without broad storage permissions. |
| **Zero Ads & Trackers** | No ad SDKs, no telemetry, no third-party analytics. |

---

## Project Structure

```text
lib/
├── core/
│   ├── theme/
│   │   ├── app_theme.dart          # Dark Slate-Navy & Clean Light Material 3 themes
│   │   └── theme_controller.dart   # SharedPreferences-backed ThemeMode notifier
│   └── widgets/
│       └── animated_widgets.dart   # TactileCard, TactilePrimaryButton, StaggeredFadeSlide, docuRoute
├── services/
│   ├── storage_service.dart        # dart:io DocuKit_Output scanner, non-destructive save, share/rename/delete
│   ├── image_service.dart          # Isolate-based B&W/High-Contrast scan filter & JPEG/PDF compressor
│   └── pdf_service.dart            # Pure-Dart PDF creator, merger, splitter & AES-256 encryptor
├── features/
│   ├── dashboard/                  # Bento dashboard, custom-painted scanner hero, recent documents
│   ├── images_to_pdf/              # Multi-image picker, reorderable list, scan filter & PDF generator
│   ├── compressor/                 # Visual Before/After bars, quality slider & target settings
│   ├── pdf_viewer/                 # Offline native-rendered zoomable PDF reader
│   ├── merge_split/                # Segmented Merge & Split PDF toolkit
│   └── password_protect/           # Local AES-256 PDF password encryption
└── main.dart                       # App entry point & system UI overlay styling
```

---

## Getting Started

```bash
git clone https://github.com/abdulhanan-ai/docukit.git
cd docukit
flutter pub get
flutter build apk --release
```

The release APK will be generated at:
`build/app/outputs/flutter-apk/app-release.apk`
