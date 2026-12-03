#!/usr/bin/env ruby
# Generates tvos/Runner.xcodeproj: the Apple TV app (Runner) and its Top Shelf
# extension. Flutter has no tvOS target, so this project is hand-built:
#   - "Build Flutter" compiles the Dart app for the prebuilt tvOS engine
#     (scripts/xcode_appletv.sh build) before any native source compiles;
#   - native plugins are compiled from source (Runner/Plugins), together with
#     the audio engine shared with the iPhone app (ios/Runner/Audio) and the
#     vendored audio_service (packages/audio_service);
#   - "Embed Flutter" copies App/Flutter.framework into the app and signs them
#     (scripts/xcode_appletv.sh sync_version).
# No CocoaPods. Rerun after adding or removing a native source file:
#   ruby tvos/scripts/generate_project.rb
require 'fileutils'
require 'xcodeproj'

TVOS = File.expand_path('..', __dir__)
PATH = File.join(TVOS, 'Runner.xcodeproj')
FileUtils.rm_rf(PATH)
project = Xcodeproj::Project.new(PATH)
project.root_object.attributes['LastUpgradeCheck'] = '2600'

DEPLOYMENT = '15.0'

# ---------------------------------------------------------------- groups ---
flutter_group = project.main_group.new_group('Flutter', 'Flutter')
xc = {}
%w[Common Debug Release Generated].each do |name|
  xc[name] = flutter_group.new_file("#{name}.xcconfig")
end
flutter_group.new_file('AppFrameworkInfo.plist')

runner_group = project.main_group.new_group('Runner', 'Runner')
shared_group = project.main_group.new_group('Shared with iOS', '..')
shelf_group = project.main_group.new_group('TopShelfExtension', 'TopShelfExtension')
scripts_group = project.main_group.new_group('scripts', 'scripts')
%w[xcode_appletv.sh fetch_engine.sh generate_project.rb build_ipa.sh].each do |f|
  scripts_group.new_file(f) if File.exist?(File.join(TVOS, 'scripts', f))
end

def add_tree(group, dir, pattern)
  Dir.glob(File.join(dir, pattern)).sort.map do |abs|
    rel = abs.delete_prefix(dir + '/')
    sub = File.dirname(rel).split('/').reject { |p| p == '.' }
    g = sub.reduce(group) { |acc, part| acc[part] || acc.new_group(part, part) }
    g.new_file(File.basename(rel))
  end
end

runner_dir = File.join(TVOS, 'Runner')
runner_sources = add_tree(runner_group, runner_dir, '**/*.{swift,m}')
add_tree(runner_group, runner_dir, '**/*.h')
runner_resources = [
  runner_group.new_file('Assets.xcassets'),
]
base = runner_group.new_variant_group('Main.storyboard')
base.new_file('Base.lproj/Main.storyboard').name = 'Base'
launch = runner_group.new_variant_group('LaunchScreen.storyboard')
launch.new_file('Base.lproj/LaunchScreen.storyboard').name = 'Base'
runner_resources += [base, launch]
runner_group.new_file('Info.plist')
runner_group.new_file('Runner.entitlements')

# Sources shared with the iPhone app / vendored packages, by reference, so a
# fix there reaches the TV without copying.
shared_sources = [
  'ios/Runner/Audio/AbsorbAudioEngine.swift',
  'ios/Runner/Audio/AbsorbAudioEngineEvents.swift',
  'ios/Runner/Audio/AbsorbAudioBridge.swift',
  'ios/Runner/Audio/AudioEQProcessor.m',
  'packages/audio_service/darwin/audio_service/Sources/audio_service/AudioServicePlugin.m',
].map { |p| shared_group.new_file(p) }
shared_group.new_file('ios/Runner/Audio/AudioEQProcessor.h')

shelf_sources = [shelf_group.new_file('TopShelfProvider.swift')]
shelf_group.new_file('Info.plist')
shelf_group.new_file('TopShelfExtension.entitlements')

# ---------------------------------------------------------------- Runner ---
runner = project.new_target(:application, 'Runner', :tvos, DEPLOYMENT, nil, :swift)
runner.build_configurations.each do |config|
  config.base_configuration_reference = config.name == 'Debug' ? xc['Debug'] : xc['Release']
  s = config.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = '$(ABSORB_BUNDLE_ID)'
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['INFOPLIST_FILE'] = 'Runner/Info.plist'
  s['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['ASSETCATALOG_COMPILER_APPICON_NAME'] = 'AppIcon'
  s['CURRENT_PROJECT_VERSION'] = '$(FLUTTER_BUILD_NUMBER)'
  s['MARKETING_VERSION'] = '$(FLUTTER_BUILD_NAME)'
  s['SWIFT_VERSION'] = '5.0'
  s['ENABLE_BITCODE'] = 'NO'
  s['ENABLE_USER_SCRIPT_SANDBOXING'] = 'NO'
  s['CLANG_ENABLE_MODULES'] = 'YES'
  s['TVOS_DEPLOYMENT_TARGET'] = DEPLOYMENT
  s['SWIFT_OPTIMIZATION_LEVEL'] = config.name == 'Debug' ? '-Onone' : '-O'
  s.delete('INFOPLIST_KEY_UILaunchStoryboardName')
end

build_flutter = runner.new_shell_script_build_phase('Build Flutter')
build_flutter.shell_script = "/bin/bash \"$SOURCE_ROOT/scripts/xcode_appletv.sh\" build\n"
build_flutter.always_out_of_date = '1'
# Before Sources: Swift needs Flutter.framework in BUILT_PRODUCTS_DIR.
runner.build_phases.delete(build_flutter)
runner.build_phases.unshift(build_flutter)

runner.add_file_references(runner_sources + shared_sources)
runner.add_resources(runner_resources)
%w[AVFoundation MediaPlayer TVServices Accelerate MediaToolbox].each do |fw|
  runner.add_system_framework(fw)
end
runner.add_system_library('sqlite3')

# --------------------------------------------------------- Top Shelf ext ---
shelf = project.new_target(:tv_extension, 'TopShelfExtension', :tvos, DEPLOYMENT, nil, :swift)
shelf.build_configurations.each do |config|
  config.base_configuration_reference = xc['Common']
  s = config.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = '$(ABSORB_BUNDLE_ID).TopShelfExtension'
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['INFOPLIST_FILE'] = 'TopShelfExtension/Info.plist'
  s['CODE_SIGN_ENTITLEMENTS'] = 'TopShelfExtension/TopShelfExtension.entitlements'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['CURRENT_PROJECT_VERSION'] = '$(FLUTTER_BUILD_NUMBER)'
  s['MARKETING_VERSION'] = '$(FLUTTER_BUILD_NAME)'
  s['SWIFT_VERSION'] = '5.0'
  s['APPLICATION_EXTENSION_API_ONLY'] = 'YES'
  s['SKIP_INSTALL'] = 'YES'
  s['TVOS_DEPLOYMENT_TARGET'] = DEPLOYMENT
  s['LD_RUNPATH_SEARCH_PATHS'] = '$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks'
  # Common.xcconfig carries the Runner's Flutter/ObjC settings; the
  # extension uses none of them.
  s['OTHER_LDFLAGS'] = ''
  s['SWIFT_OBJC_BRIDGING_HEADER'] = ''
  s['FRAMEWORK_SEARCH_PATHS'] = ''
  s['HEADER_SEARCH_PATHS'] = ''
end
shelf.add_file_references(shelf_sources)
shelf.add_system_framework('TVServices')

runner.add_dependency(shelf)
embed = runner.new_copy_files_build_phase('Embed App Extensions')
embed.dst_subfolder_spec = Xcodeproj::Constants::COPY_FILES_BUILD_PHASE_DESTINATIONS[:plug_ins]
embed.add_file_reference(shelf.product_reference).settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }

# Last: embed + sign the Flutter frameworks, sync the version into the plists.
embed_flutter = runner.new_shell_script_build_phase('Embed Flutter')
embed_flutter.shell_script = "/bin/bash \"$SOURCE_ROOT/scripts/xcode_appletv.sh\" sync_version\n"
embed_flutter.always_out_of_date = '1'

project.build_configurations.each do |config|
  config.build_settings['SDKROOT'] = 'appletvos'
  config.build_settings['TVOS_DEPLOYMENT_TARGET'] = DEPLOYMENT
end

project.save

# Shared scheme, so xcodebuild and a fresh Xcode both find "Runner".
scheme = Xcodeproj::XCScheme.new
scheme.configure_with_targets(runner, nil, launch_target: true)
scheme.save_as(PATH, 'Runner', true)
puts "Wrote #{PATH}"
