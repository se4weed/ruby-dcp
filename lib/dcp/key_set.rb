# frozen_string_literal: true
require_relative 'xml'
require_relative 'content_key'

module DCP
  class KeySet
    include Enumerable
    TRACK_KEY_TYPES = {picture: 'MDIK', sound: 'MDAK', subtitle: 'MDSK', closed_caption: 'MDSK'}.freeze
    attr_reader :cpl_id

    def initialize(cpl_id, keys)
      @cpl_id = cpl_id
      @keys = keys.to_h { |key| [key.id, key] }.freeze

      raise DecryptionError, 'Duplicate decrypted key IDs' unless @keys.size == keys.size

      freeze
    end

    def each(&block) = @keys.each_value(&block)
    def [](id)
      key = @keys[XML.uuid(id)]

      raise MissingAsset, "Missing content key: #{id}" unless key

      key
    end
    def size = @keys.size

    # Explicitly exposes AES bytes to the caller's media backend. No signature/clock authorization.
    def for_composition(composition)
      raise DecryptionError, 'KDM targets another CPL' unless composition.id == cpl_id
      composition.tracks.select(&:encrypted?).to_h do |track|
        key = self[track.key_id]
        unless key.type == TRACK_KEY_TYPES.fetch(track.type)
          raise DecryptionError, "Content key type #{key.type} does not match #{track.type} track: #{track.asset_id}"
        end
        [key.id, key.bytes]
      end.freeze
    end
  end
end
