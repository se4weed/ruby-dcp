# frozen_string_literal: true
require_relative 'lib/dcp/version'
Gem::Specification.new do |spec|
  spec.name = 'ruby-dcp'
  spec.version = DCP::VERSION
  spec.authors = ['se4weed']
  spec.summary = 'Read Digital Cinema Packages and build playback timelines in Ruby'
  spec.description = 'SMPTE and Interop DCP metadata, asset resolution, PKL integrity checks, playback plans and KDM key inspection. No video decoder or DCI certification.'
  spec.license = 'MIT'
  spec.homepage = 'https://github.com/se4weed/ruby-dcp'
  spec.metadata['source_code_uri'] = spec.homepage
  spec.metadata['bug_tracker_uri'] = "#{spec.homepage}/issues"
  spec.metadata['changelog_uri'] = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata['allowed_push_host'] = 'https://rubygems.org'
  spec.required_ruby_version = '>= 3.1'
  spec.files = Dir['lib/**/*.rb', 'exe/*', 'README.md', 'LICENSE', 'CHANGELOG.md']
  spec.bindir = 'exe'
  spec.executables = ['dcp-info']
  spec.require_paths = ['lib']
  spec.add_dependency 'rexml', '>= 3.4.4', '< 4'
  spec.add_dependency 'base64', '>= 0.2', '< 1'
  spec.add_dependency 'openssl', '>= 3', '< 5'
  spec.metadata['rubygems_mfa_required'] = 'true'
end
