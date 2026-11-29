# frozen_string_literal: true
require_relative 'dcp/version'
require_relative 'dcp/errors'
require_relative 'dcp/xml'
require_relative 'dcp/asset'
require_relative 'dcp/track'
require_relative 'dcp/reel'
require_relative 'dcp/composition'
require_relative 'dcp/track_segment'
require_relative 'dcp/playback_segment'
require_relative 'dcp/package'
require_relative 'dcp/content_key'
require_relative 'dcp/key_set'
require_relative 'dcp/kdm'

module DCP
  def self.open(directory, verify: false) = Package.open(directory, verify: verify)
end
