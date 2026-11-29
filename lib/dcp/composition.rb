# frozen_string_literal: true
require_relative 'reel'

module DCP
  class Composition
    attr_reader :id, :title, :content_kind, :reels, :standard, :path

    def self.open(path) = new(XML.read(path), path: Pathname.new(path))

    def initialize(root, path: nil)
      @standard = XML.standard(root, 'CompositionPlaylist')
      @path = path
      @id = XML.id(root)
      @title = XML.text(root, 'ContentTitleText').freeze
      @content_kind = XML.text(root, 'ContentKind').freeze
      @reels = XML.children(XML.child(root, 'ReelList'), 'Reel').map { |n| Reel.new(n) }.freeze
      validate_reels!
      freeze
    end

    def tracks = reels.flat_map(&:tracks).freeze
    def duration_seconds = reels.sum(Rational(0), &:duration_seconds)
    def encrypted? = tracks.any?(&:encrypted?)
    def key_ids = tracks.filter_map(&:key_id).uniq.freeze

    private

    def validate_reels!
      raise InvalidPackage, "Empty reel list: #{id}" if reels.empty?
      raise InvalidPackage, "Duplicate reel IDs: #{id}" unless reels.map(&:id).uniq.size == reels.size
    end
  end
end
