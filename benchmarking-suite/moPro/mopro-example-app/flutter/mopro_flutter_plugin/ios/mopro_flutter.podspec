#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint mopro_flutter.podspec` to validate before publishing.
#

Pod::Spec.new do |s|
  s.name             = 'mopro_flutter'
  s.version          = '0.0.1'
  s.summary          = 'A new Flutter plugin project.'
  s.description      = <<-DESC
A new Flutter plugin project.
                       DESC
  s.homepage         = 'http://example.com'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Your Company' => 'email@example.com' }
  s.source           = { :path => '.' }
  s.source_files = 'Classes/**/*'
  
  s.vendored_frameworks = 'Frameworks/MoproBindings.xcframework'
  s.preserve_paths = 'Frameworks/MoproBindings.xcframework/**/*'
  s.libraries = 'c++'
  s.frameworks = 'Metal', 'MetalKit', 'Security', 'SystemConfiguration', 'CoreGraphics', 'MetalPerformanceShaders'
  s.dependency 'Flutter'
  s.platform = :ios, '17.0'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'x86_64',
    'SWIFT_INCLUDE_PATHS' => '"$(PODS_TARGET_SRCROOT)/Frameworks/MoproBindings.xcframework/ios-arm64/Headers/mopro_example_app"',
  }
  s.swift_version = '5.0'
end
