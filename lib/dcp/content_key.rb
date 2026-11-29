# frozen_string_literal: true

module DCP
  class ContentKey
    attr_reader :id, :type, :cpl_id, :not_before, :not_after, :bytes

    def initialize(id:, type:, cpl_id:, not_before:, not_after:, bytes:)
      @id = id
      @type = type.freeze
      @cpl_id = cpl_id
      @not_before = not_before.freeze
      @not_after = not_after.freeze
      @bytes = bytes.freeze
      freeze
    end

    def active_at?(time) = time >= not_before && time < not_after
    def inspect = "#<DCP::ContentKey id=#{id} type=#{type} bytes=[REDACTED]>"
  end
end
