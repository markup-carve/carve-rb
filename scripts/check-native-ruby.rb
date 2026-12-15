# frozen_string_literal: true

require "rubygems/package"

source = Gem::Specification.load(File.expand_path("../carve.gemspec", __dir__))
package = Gem::Package.new(ARGV.fetch(0))
spec = package.spec
binaries = package.contents.grep(/\.(?:so|bundle|dll)\z/)
requested = ARGV.fetch(1).split(",").map { |minor| Gem::Version.new(minor) }.sort
abort "No Ruby ABIs requested" if requested.empty?

abis = binaries.map do |path|
  minor = path[%r{\Alib/carve/(\d+\.\d+)/carve\.(?:so|bundle|dll)\z}, 1]
  abort "#{spec.full_name}: unexpected binary #{path}" unless minor

  Gem::Version.new(minor)
end.sort

unless abis == requested
  abort "#{spec.full_name}: expected binaries for #{requested.join(', ')}, got #{abis.join(', ')}"
end

# The only extra constraint is rake-compiler's upper bound. Newer Rubies
# must resolve to the source gem until there is a binary for their ABI.
ceiling = "< #{abis.last.to_s.succ}.dev"
expected = Gem::Requirement.new(*source.required_ruby_version.as_list, ceiling)
actual = spec.required_ruby_version
abort "#{spec.full_name}: expected #{expected}, got #{actual}" unless actual == expected
unless actual == Gem::Requirement.new(">= #{abis.first}", ceiling)
  abort "#{spec.full_name}: binaries for #{abis.join(', ')} disagree with #{actual}"
end

puts "#{spec.full_name}: Ruby #{actual}, binaries for #{abis.join(', ')}"
