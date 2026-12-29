# Run on Codemagic's disposable clone only. CocoaPods provides xcodeproj.
require 'xcodeproj'

project_path = File.expand_path('../../ios/Runner.xcodeproj', __dir__)
project = Xcodeproj::Project.open(project_path)
runner = project.targets.find { |target| target.name == 'Runner' } or abort 'Runner missing'
# Swift's DEBUG condition is independent of GCC's DEBUG=1 definition.
# Enable the simulator-only native verification probe in the disposable Debug target.
runner.build_configurations.find { |c| c.name == 'Debug' }.build_settings['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = '$(inherited) DEBUG'
abort 'Fixture target already exists' if project.targets.any? { |target| target.name == 'RoomActivityUITests' }
target = project.new_target(:ui_test_bundle, 'RoomActivityUITests', :ios, '16.2')
target.add_dependency(runner)
file = project.main_group.new_file('../tool/ios_activity_verification/RoomActivityUITests.swift')
target.add_file_references([file])
target.build_configurations.each do |configuration|
  # Xcodeproj's generated UI-test template leaves PRODUCT_NAME unset.
  # Xcode then forms an empty .xctest wrapper and colliding runner outputs.
  configuration.build_settings['PRODUCT_NAME'] = '$(TARGET_NAME)'
  configuration.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.sadafm.mobile.RoomActivityUITests'
  configuration.build_settings['GENERATE_INFOPLIST_FILE'] = 'YES'
  configuration.build_settings['TEST_TARGET_NAME'] = 'Runner'
  configuration.build_settings['SWIFT_VERSION'] = '5.0'
  configuration.build_settings['CODE_SIGNING_ALLOWED'] = 'NO'
  configuration.build_settings['TARGETED_DEVICE_FAMILY'] = '1,2'
end
project.root_object.attributes['TargetAttributes'] ||= {}
project.root_object.attributes['TargetAttributes'][target.uuid] = { 'TestTargetID' => runner.uuid }
project.save
scheme_path = File.join(project_path, 'xcshareddata/xcschemes/Runner.xcscheme')
scheme = Xcodeproj::XCScheme.new(scheme_path)
scheme.add_test_target(target)
scheme.save_as(project_path, 'RoomActivityFixture', true)
