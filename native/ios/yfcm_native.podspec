Pod::Spec.new do |s|
  s.name             = 'yfcm_native'
  s.version          = '1.0.0'
  s.summary          = 'The camera of iOS, and the Rust library of yfcm.'
  s.homepage         = 'https://github.com/qa-p1/yfcm'
  s.license          = { :type => 'MIT' }
  s.author           = { 'yfcm contributors' => 'noreply@github.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.public_header_files = 'Classes/yfcm.h', 'Classes/yfcm_film.h'
  s.dependency 'Flutter'
  s.platform = :ios, '16.0'
  s.swift_version = '5.0'
  s.frameworks = 'AVFoundation', 'CoreLocation', 'CoreMedia', 'Metal', 'CoreVideo', 'CoreImage', 'ImageIO', 'LocalAuthentication', 'Photos', 'PhotosUI', 'QuartzCore', 'Security', 'Speech', 'VideoToolbox', 'Vision', 'WatchConnectivity', 'WidgetKit'
  s.weak_frameworks = 'AVKit'

  s.script_phase = {
    :name => 'Build Rust library',
    :script => 'sh "$PODS_TARGET_SRCROOT/../cargokit/build_pod.sh" ../../rust/bridge rust_lib_yfcm',
    :execution_position => :before_compile,
    :input_files => ['${BUILT_PRODUCTS_DIR}/cargokit_phony'],
    :output_files => ['${BUILT_PRODUCTS_DIR}/librust_lib_yfcm.a'],
  }
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386',
    'OTHER_LDFLAGS' => '-force_load ${BUILT_PRODUCTS_DIR}/librust_lib_yfcm.a',
  }
end
