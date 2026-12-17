# Makes the exported UnityFramework target buildable.
#
# Run after every Unity export, before building iOS. The export is generated
# fresh each time, so these settings never survive it.
#
# This used to live inside cd_ios.yaml as a heredoc, which meant CI was the
# only place it ran. That was fine while CocoaPods hid the problem locally,
# and stopped being fine the moment the app moved to Swift Package Manager:
# SPM makes the plugin `import UnityFramework` as a real module, so a broken
# module map fails the build on a developer's machine too.
#
# What each setting is for:
#
# SWIFT_INSTALL_OBJC_HEADER=NO — UnityFramework is not Swift-free (Unity IAP
#   ships Swift), so Xcode writes a module map declaring UnityFramework-Swift.h
#   and then never produces that header. The build fails with
#   "header 'UnityFramework-Swift.h' not found".
#
# BUILD_LIBRARY_FOR_DISTRIBUTION=NO and SWIFT_ENABLE_LIBRARY_EVOLUTION=NO —
#   with these on, Xcode emits a .swiftinterface that then fails its own
#   verification, because Unity IAP's Swift types resolve against the
#   UnityFramework CLASS of the same name as the module ("not a member type").
#
# DEFINES_MODULE=YES and deleting MODULEMAP_FILE — let Xcode generate the map
#   itself. Supplying a hand-written one was tried and did not work.

require "xcodeproj"

project_path = "ios/unityLibrary/Unity-iPhone.xcodeproj"
abort("Not found: #{project_path} — export Unity first") unless Dir.exist?(project_path)

project = Xcodeproj::Project.open(project_path)
patched = 0

project.targets.each do |target|
  next unless target.name == "UnityFramework"

  target.build_configurations.each do |config|
    config.build_settings["DEFINES_MODULE"] = "YES"
    config.build_settings["SWIFT_INSTALL_OBJC_HEADER"] = "NO"
    config.build_settings["BUILD_LIBRARY_FOR_DISTRIBUTION"] = "NO"
    config.build_settings["SWIFT_ENABLE_LIBRARY_EVOLUTION"] = "NO"
    config.build_settings.delete("MODULEMAP_FILE")
  end

  patched += 1
end

abort("UnityFramework target not found in #{project_path}") if patched.zero?

project.save
puts "Patched UnityFramework build settings."
