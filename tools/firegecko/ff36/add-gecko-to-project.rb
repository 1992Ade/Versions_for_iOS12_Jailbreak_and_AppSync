# Adds FireGecko's Gecko layer to Firefox 36's Client target
# (Client.xcodeproj): the Swift and Objective-C files copied into
# Client/FireGecko, GeckoView.framework, Gecko's libraries and the settings
# Swift concurrency needs on iOS 12.
#
#   ruby add-gecko-to-project.rb <Client.xcodeproj> <GeckoView products dir> <Gecko dist>
require "xcodeproj"

project_path, products_dir, gecko_dist = ARGV
abort "usage: add-gecko-to-project.rb <project> <products> <gecko dist>" unless gecko_dist

project = Xcodeproj::Project.open(project_path)
browser_dir = File.expand_path("../../../browser", __dir__)
target = project.targets.find { |t| t.name == "Client" } or abort "No Client target"

group = project.main_group.find_subpath("Client/FireGecko", true)
group.set_source_tree("<group>")
group.set_path("FireGecko")
sources_dir = File.join(File.dirname(project_path), "Client", "FireGecko")
files = Dir.glob(File.join(sources_dir, "*.{swift,m}")).sort
abort "No FireGecko sources in #{sources_dir}" if files.empty?
refs = files.map { |path| group.new_reference(File.basename(path)) }
target.add_file_references(refs)
puts "Client: #{refs.size} FireGecko sources"

swift_flags = "-Xfrontend -disable-availability-checking -Xllvm -sil-disable-pass=object-outliner"
libs = %w[-lmozglue -lnss3 -lfreebl3 -lsoftokn3 -llgpllibs -lmozavcodec -lmozavutil -lgkcodecs]
target.build_configurations.each do |config|
  settings = config.build_settings
  add = lambda do |key, values|
    current = settings[key] || "$(inherited)"
    current = current.join(" ") if current.is_a?(Array)
    settings[key] = ([current] + values).join(" ")
  end
  add.call("FRAMEWORK_SEARCH_PATHS", ["\"#{products_dir}\""])
  add.call("HEADER_SEARCH_PATHS", ["\"#{gecko_dist}/include\"", "\"#{gecko_dist}/include/GeckoView\"",
                                   "\"$(SRCROOT)/Client/FireGecko\""] +
                                  # GeckoView's Swift module was built with Reynard's bridging
                                  # header, which Client loads again: find the headers it imports.
                                  %w[Reynard/Bridging Reynard/JIT Reynard/Shared Helper
                                     GeckoView/Runtime GeckoView/Support].map { |dir| "\"#{browser_dir}/#{dir}\"" })
  add.call("LIBRARY_SEARCH_PATHS", ["\"#{gecko_dist}/bin\""])
  add.call("OTHER_SWIFT_FLAGS", [swift_flags])
  add.call("OTHER_LDFLAGS", ["-framework", "GeckoView", "\"#{gecko_dist}/bin/XUL\""] + libs +
           # Frameworks newer than iOS 12 (WidgetKit brings SwiftUI): weak, or the
           # app can't launch on iOS 12 ("Library not loaded: SwiftUI"). Their
           # code only runs from iOS 13/14 on. Client target only: in the
           # xcconfig for every target, it replaced the targets' own flags.
           %w[SwiftUI WidgetKit BackgroundTasks Combine].flat_map { |f| ["-weak_framework", f] })
  add.call("LD_RUNPATH_SEARCH_PATHS", ["@executable_path/Frameworks/GeckoView.framework"])
end

# Extensions FireGecko for iOS 12 leaves out: WidgetKit (iOS 14 only, doesn't
# compile for iOS 12), the Today widget (not wanted on iOS 12) and the
# notification service (Firefox account sync notifications; no account).
project.targets.select { |t| %w[WidgetKitExtension Today NotificationService].include?(t.name) }.each do |widget|
  target.dependencies.select { |d| d.target == widget || d.name == widget.name }.each do |dependency|
    target.dependencies.delete(dependency)
  end
  target.copy_files_build_phases.each do |phase|
    phase.files.select { |f| f.file_ref == widget.product_reference }.each { |f| phase.remove_build_file(f) }
  end
  puts "Client: #{widget.name} left out"
end

project.save
puts "Saved #{project_path}"
