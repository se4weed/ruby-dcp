# frozen_string_literal: true
require_relative 'track'

module DCP
  class Reel
    attr_reader :id, :tracks, :metadata_xml

    def initialize(node)
      @id = XML.id(node)
      list = XML.child(node, 'AssetList')
      validate_asset_types!(list)

      @tracks = list.elements.select { |el| Track::TYPES.key?(el.name) }.map { |el| Track.new(el) }.freeze
      @metadata_xml = list.elements.select { |el| metadata_asset?(el, list.namespace) }.map { |el| el.to_s.freeze }.freeze
      validate_tracks!
      freeze
    end

    def picture = tracks.find { |t| t.type == :picture }
    def sound = tracks.find { |t| t.type == :sound }
    def duration_seconds = (picture || sound).duration_seconds

    private

    def validate_asset_types!(list)
      list.elements.each do |element|
        media = element.namespace == list.namespace && Track::TYPES.key?(element.name)
        next if media || metadata_asset?(element, list.namespace)

        raise UnsupportedFormat, "Unsupported reel asset: #{element.expanded_name} (#{element.namespace})"
      end
    end

    def validate_tracks!
      %i[picture sound subtitle].each do |kind|
        raise InvalidPackage, "Multiple #{kind} tracks in reel #{id}" if tracks.count { |t| t.type == kind } > 1
      end
      raise InvalidPackage, "No picture or sound track in reel #{id}" unless picture || sound
      if picture && sound && picture.duration_seconds != sound.duration_seconds
        raise InvalidPackage, "Picture/sound duration mismatch in reel #{id}"
      end
      tracks.each do |track|
        if track.duration_seconds > duration_seconds
          raise InvalidPackage, "#{track.type} duration exceeds reel duration: #{id}"
        end
      end
    end

    def metadata_asset?(el, cpl_namespace)
      (el.name == 'MainMarkers' && el.namespace == cpl_namespace) ||
        (el.name == 'CompositionMetadataAsset' && el.namespace == 'http://www.smpte-ra.org/schemas/429-16/2014/CPL-Metadata')
    end
  end
end
