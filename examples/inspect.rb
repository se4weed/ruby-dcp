# frozen_string_literal: true
require 'dcp'
abort 'Usage: ruby -Ilib examples/inspect.rb DIRECTORY' unless ARGV.size == 1
package = DCP.open(ARGV.fetch(0), verify: true)
package.compositions.each do |composition|
  puts "#{composition.title}: #{composition.duration_seconds} seconds"
  package.playback_plan(composition.id).each do |segment|
    puts "  Reel #{segment.reel_id} @ #{segment.timeline_start}s, duration #{segment.duration_seconds}s"
    segment.tracks.each do |track|
      puts "    #{track.track.type}: #{track.path}, from #{track.start_seconds}s"
    end
  end
end
