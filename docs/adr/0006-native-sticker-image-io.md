# Native Method Channels for Activity Sticker Image I/O

GPX Lab renders **Activity Stickers** offline by rasterizing Flutter widgets (`RepaintBoundary`) into tightly cropped transparent PNGs, and handles gallery saves and PNG clipboard copies through lightweight native Swift (`PHPhotoLibrary`, `UIPasteboard`) and Kotlin (`MediaStore`, `FileProvider` with `ClipboardManager`) method channels behind `PlatformIoPort`, while reusing `share_plus` for OS sharing. This keeps native dependencies minimal, avoids heavy cross-language plugin toolchains, preserves deterministic widget-test faking behind `PlatformIoPort`, and guarantees exact transparent PNG clipboard behavior for pasting into Instagram Stories.

## Considered Options

- **Third-party gallery and clipboard plugins (`gal`, `super_clipboard`)**: Rejected because image-clipboard plugins add large native or Rust build dependencies and extra version-coupling risk for two narrow platform APIs that take under 60 lines each in Swift and Kotlin.
- **Reusing `FilePicker.saveFile` and text-only `Clipboard`**: Rejected because users expect `Save` to place **Activity Stickers** directly into Photos/Gallery and `Copy` to put raw PNG data on the system clipboard for one-tap Instagram Story pasting.

## Consequences

- `PlatformIoPort` adds `saveImageToGallery`, `copyImageToClipboard`, and `shareImageFile`, requiring updates to the shared test doubles in `test/app/` and `test/port/`.
- `DevicePlatformIoPort` extends MIME-type mapping to recognize `.png` (`image/png`) for `share_plus` exports.
- iOS requires `NSPhotoLibraryAddUsageDescription` in `ios/Runner/Info.plist` (write-only; no photo-library read permission is needed because Sticker Studio uses dark and light checkerboard previews).
- Android requires a `FileProvider` configuration for `content://` clipboard URIs and `WRITE_EXTERNAL_STORAGE` capped at `android:maxSdkVersion="28"` for API 26 to 28 `MediaStore` writes.
