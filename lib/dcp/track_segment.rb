# frozen_string_literal: true

module DCP
  TrackSegment = Struct.new(:track, :asset, keyword_init: true) do
    def path = asset.path
    def start_seconds = track.start_seconds
    def duration_seconds = track.duration_seconds
    def key_id = track.key_id
  end
end
