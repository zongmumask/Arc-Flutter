Pod::Spec.new do |s|
  s.name = 'arc_pdfium_flutter'
  s.version = '0.0.1'
  s.summary = 'Flutter FFI plugin for ArcPDFium (vendored PDFium + compiled extensions).'
  s.description = <<-DESC
Vendored PDFium/HarfBuzz XCFrameworks, the matching internal header mirror and
ArcPDFium extension sources compiled into the plugin framework. The Dart side
bindings are generated with ffigen from the public C headers only.
                       DESC
  s.homepage = 'https://github.com/zongmumask/ArcPDFium'
  s.license = { :file => '../LICENSE' }
  s.author = { 'Arc Team' => 'zongmumask@gmail.com' }
  s.source = { :path => '.' }

  # The extension sources are compiled by the consumer, exactly as in the
  # original ArcPDFium podspec. Core internal headers are build-time inputs.
  s.source_files = [
    'Classes/**/*.{c,h}',
    'native/Extensions/**/*.{cpp,h}',
    'native/StandardHeaders/*.h',
  ]
  s.public_header_files = [
    'native/StandardHeaders/*.h',
    'native/Extensions/fpdf*_ext.h',
    'native/Extensions/fpdf_font_subset.h',
  ]

  # Prebuilt, source-identical PDFium/HarfBuzz slices.
  s.vendored_frameworks = [
    'native/Vendors/Pdfium.xcframework',
    'native/Vendors/HarfBuzz.xcframework',
  ]
  s.dependency 'FlutterMacOS'
  s.platform = :osx, '13.0'

  header_paths = [
    '$(PODS_TARGET_SRCROOT)',
    '$(PODS_TARGET_SRCROOT)/Classes',
    '$(PODS_TARGET_SRCROOT)/native/StandardHeaders',
    '$(PODS_TARGET_SRCROOT)/native/Extensions',
    '$(PODS_TARGET_SRCROOT)/native/PdfiumHeaders',
    '$(PODS_TARGET_SRCROOT)/native/PdfiumHeaders/public',
    '$(PODS_TARGET_SRCROOT)/native/PdfiumHeaders/third_party/freetype/src/include',
    '$(PODS_TARGET_SRCROOT)/native/PdfiumHeaders/third_party/freetype/include',
    '$(PODS_TARGET_SRCROOT)/native/PdfiumHeaders/third_party/libjpeg',
    '$(PODS_TARGET_SRCROOT)/native/Vendors/Pdfium.xcframework/macos-arm64_x86_64/Headers',
    '$(PODS_TARGET_SRCROOT)/native/Vendors/HarfBuzz.xcframework/macos-arm64_x86_64/Headers',
  ]

  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'USE_HEADERMAP' => 'NO',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'gnu++20',
    'CLANG_CXX_LIBRARY' => 'libc++',
    'HEADER_SEARCH_PATHS' => header_paths,
    'OTHER_LDFLAGS' => [
      '$(inherited)',
      '-Wl,-exported_symbol,_ArcPdf_*',
      '-framework CoreFoundation',
      '-framework CoreGraphics',
      '-framework CoreText',
    ],
  }
  s.user_target_xcconfig = {
    'HEADER_SEARCH_PATHS' => header_paths,
  }
  s.swift_version = '5.0'
end
