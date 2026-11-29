# frozen_string_literal: true

module DCP
  PlaybackSegment = Struct.new(:reel_id, :timeline_start, :duration_seconds, :tracks, keyword_init: true) do
    def picture = tracks.find { |t| t.track.type == :picture }
    def sound = tracks.find { |t| t.track.type == :sound }
    def timeline_end = timeline_start + duration_seconds
  end
end
