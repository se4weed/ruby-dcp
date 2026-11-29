# frozen_string_literal: true
require_relative 'xml'

module DCP
  class Track
    TYPES = {'MainPicture' => :picture, 'MainSound' => :sound, 'MainSubtitle' => :subtitle, 'MainClosedCaption' => :closed_caption}.freeze
    attr_reader :asset_id, :type, :edit_rate, :intrinsic_duration, :entry_point, :duration, :key_id, :language

    def initialize(node)
      @type = TYPES.fetch(node.name)
      @asset_id = XML.id(node)
      @edit_rate = parse_edit_rate(node)
      @intrinsic_duration = XML.integer(node, 'IntrinsicDuration', min: 1)
      @entry_point = XML.integer(node, 'EntryPoint', default: 0)
      @duration = XML.integer(node, 'Duration', default: intrinsic_duration - entry_point, min: 1)
      @key_id = XML.id(node, 'KeyId', required: false)
      @language = XML.text(node, 'Language', required: false)&.freeze

      validate_interval!
      freeze
    end

    def encrypted? = !key_id.nil?
    def start_seconds = entry_point / edit_rate
    def duration_seconds = duration / edit_rate
    def end_seconds = start_seconds + duration_seconds

    private

    def parse_edit_rate(node)
      parts = XML.text(node, 'EditRate').split

      unless parts.size == 2 && parts.all? { |part| part.match?(/\A[1-9]\d*\z/) }
        raise InvalidXML, 'EditRate must contain two positive integers'
      end

      Rational(Integer(parts[0], 10), Integer(parts[1], 10))
    end

    def validate_interval!
      if duration <= 0 || entry_point + duration > intrinsic_duration
        raise InvalidPackage, "Track interval exceeds intrinsic duration: #{asset_id}"
      end
    end
  end
end
