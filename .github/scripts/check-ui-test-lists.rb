#!/usr/bin/env ruby
# Checks the UI test lists in .github/workflows/ci.yml (M7.6 test diet):
# 1. every XCTestCase class in Project2UITests/ is in at least one `full` list,
#    so the nightly run never misses a class (except the ones in NOT_IN_CI);
# 2. every `smoke` entry Class/testMethod exists, because xcodebuild runs nothing
#    (and stays green) for an -only-testing that matches no test;
# 3. every class named in a `full` list exists.
# Lists hold `-only-testing:` flags, plus `-skip-testing:` for unit tests kept out of smoke
# (timing tests, nightly only).
# Run from the repository root: ruby .github/scripts/check-ui-test-lists.rb

require "yaml"

WORKFLOW = ".github/workflows/ci.yml"
UI_TESTS_DIR = "Project2UITests"
# Deliberately not run in CI (see the comment at the top of ci.yml).
NOT_IN_CI = ["TipJarStoreKitUITests", "AppStoreScreenshotsUITests", "AppPreviewUITests"].freeze

# class name => [test method names]
classes = {}
Dir.glob(File.join(UI_TESTS_DIR, "**", "*.swift")).sort.each do |path|
  current = nil
  File.foreach(path) do |line|
    if (m = line.match(/^\s*(?:final\s+)?class\s+(\w+)\s*:\s*XCTestCase/))
      current = m[1]
      classes[current] ||= []
    elsif current && (m = line.match(/^\s+func\s+(test\w*)\s*\(\s*\)/))
      classes[current] << m[1]
    end
  end
end

entries = YAML.load_file(WORKFLOW).dig("jobs", "test", "strategy", "matrix", "include")
errors = []
in_full = []

entries.each do |entry|
  name = entry["name"]
  { "smoke" => entry["smoke"], "full" => entry["full"] }.each do |suite, flags|
    if flags.nil? || flags.strip.empty?
      errors << "#{name}: no `#{suite}` list"
      next
    end
    flags.split.each do |flag|
      if flag.start_with?("-skip-testing:Project2Tests/")
        # A unit test suite kept out of this set (see the comment at the top of ci.yml). It must
        # exist: a misspelled name would silently skip nothing.
        suite_name = flag.split("/")[1]
        unless Dir.glob("Project2Tests/**/*.swift").any? { |f| File.read(f).match?(/^\s*(?:final\s+)?(?:struct|class)\s+#{suite_name}\b/) }
          errors << "#{name} #{suite}: no unit test suite #{suite_name}"
        end
        next
      end
      target_path = flag.delete_prefix("-only-testing:")
      if target_path == flag
        errors << "#{name} #{suite}: not an -only-testing flag: #{flag}"
        next
      end
      target, klass, method = target_path.split("/")
      next if target != "Project2UITests" # the unit test target is run whole
      unless classes.key?(klass)
        errors << "#{name} #{suite}: no UI test class #{klass}"
        next
      end
      in_full << klass if suite == "full"
      if method && !classes[klass].include?(method)
        errors << "#{name} #{suite}: no test #{klass}/#{method}"
      end
    end
  end
end

missing = classes.keys - in_full - NOT_IN_CI
missing.each { |klass| errors << "#{klass} is in no `full` list: add it to an iPhone shard (and iPad if it touches iPad)" }

smoke_count = entries.flat_map { |e| e["smoke"].to_s.split }.grep(%r{^-only-testing:Project2UITests/\w+/\w+$}).uniq.size
total = classes.reject { |k, _| NOT_IN_CI.include?(k) }.values.sum(&:size)

if errors.empty?
  puts "UI test lists OK: #{classes.size - NOT_IN_CI.size} classes, #{total} UI tests in the full set, " \
       "#{smoke_count} smoke entries."
else
  errors.each { |e| puts "::error file=#{WORKFLOW}::#{e}" }
  exit 1
end
