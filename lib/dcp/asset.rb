# frozen_string_literal: true
require_relative 'xml'
require 'uri'
require 'digest'
require 'base64'

module DCP
  class Asset
    PATH_PARSER = URI::RFC2396_Parser.new.freeze
    HASH_ALGORITHMS = {
      'http://www.w3.org/2000/09/xmldsig#sha1' => Digest::SHA1,
      'http://www.w3.org/2001/04/xmlenc#sha256' => Digest::SHA256,
      'http://www.w3.org/2001/04/xmldsig-more#sha256' => Digest::SHA256
    }.freeze
    attr_reader :id, :relative_path, :length, :size, :hash_value, :hash_algorithm, :media_type, :original_filename

    def initialize(node, directory)
      @directory = directory
      @id = XML.id(node)
      @packing_list = read_packing_list_flag(node)

      chunk = read_chunk(node)
      @relative_path = PATH_PARSER.unescape(XML.text(chunk, 'Path')).freeze
      @length = XML.integer(chunk, 'Length', default: 0)
      path # Reject traversal, absolute paths and symlink escapes, including for missing media.
    end

    def packing_list? = @packing_list
    def exist? = path.file?

    def path
      validate_relative_path!

      candidate = @directory.join(relative_path).cleanpath
      ensure_contained!(candidate)
      validate_symlink!(candidate)
      candidate
    end

    def attach_metadata(node)
      entry_size = XML.integer(node, 'Size')
      entry_hash = XML.text(node, 'Hash').gsub(/\s/, '').freeze
      method = XML.child(node, 'HashAlgorithm', required: false)
      entry_algorithm = (method ? method.attributes['Algorithm'] : 'http://www.w3.org/2000/09/xmldsig#sha1').to_s.freeze
      entry_type = XML.text(node, 'Type').freeze
      entry_filename = XML.text(node, 'OriginalFileName', required: false)&.freeze
      unless @size
        @size, @hash_value, @hash_algorithm = entry_size, entry_hash, entry_algorithm
        @media_type, @original_filename = entry_type, entry_filename
      end
      @integrity_metadata = ((@integrity_metadata || []) + [[entry_size, entry_hash, entry_algorithm].freeze]).uniq.freeze
      self
    end

    def verify!
      raise MissingAsset, "Missing asset #{id}: #{relative_path}" unless exist?
      unless packing_list? || hash_value
        raise IntegrityError, "Asset is not listed in any PKL: #{id} (#{relative_path})"
      end

      verify_size!
      (@integrity_metadata || []).each do |entry_size, entry_hash, entry_algorithm|
        verify_size!(entry_size)
        verify_hash!(entry_hash, entry_algorithm)
      end
      true
    end

    private

    def read_packing_list_flag(node)
      flag = XML.text(node, 'PackingList', required: false)

      if flag && !%w[true false 1 0].include?(flag)
        raise InvalidXML, 'Invalid PackingList boolean'
      end

      %w[true 1].include?(flag)
    end

    def read_chunk(node)
      chunks = XML.children(XML.child(node, 'ChunkList'), 'Chunk')

      raise UnsupportedFormat, 'Only one chunk per asset is supported' unless chunks.size == 1

      chunk = chunks.first
      volume = XML.integer(chunk, 'VolumeIndex', default: 1)
      offset = XML.integer(chunk, 'Offset', default: 0)

      raise UnsupportedFormat, 'Only volume 1 is supported' unless volume == 1
      raise UnsupportedFormat, 'Nonzero chunk offsets are not supported' unless offset.zero?

      chunk
    end

    def validate_relative_path!
      raise InvalidPackage, 'Asset path contains a null byte' if relative_path.include?("\0")

      if Pathname.new(relative_path).absolute? || relative_path.include?('\\') || relative_path.match?(/\A[a-z][a-z0-9+.-]*:/i)
        raise InvalidPackage, "Asset path must be relative: #{relative_path.inspect}"
      end
    end

    def validate_symlink!(candidate)
      # Resolve an existing ancestor even when the final file is absent.
      ancestor = candidate
      ancestor = ancestor.parent until ancestor.exist? || ancestor.symlink? || ancestor.root?

      ensure_contained!(ancestor.realpath, allow_root: true)
    rescue Errno::ENOENT, Errno::ELOOP => e
      raise InvalidPackage, "Invalid asset symlink: #{e.message}"
    end

    def verify_size!(expected_size = size)
      actual_size = path.size

      if expected_size && actual_size != expected_size
        raise IntegrityError, "Size mismatch for #{relative_path}: expected #{expected_size}, got #{actual_size}"
      end
      if length.positive? && actual_size != length
        raise IntegrityError, "ASSETMAP length mismatch for #{relative_path}"
      end
    end

    def verify_hash!(value, algorithm)
      digest = HASH_ALGORITHMS[algorithm]

      raise UnsupportedFormat, "Unsupported PKL hash: #{algorithm}" unless digest

      expected = decode_hash(value)
      actual = digest.file(path).digest

      raise IntegrityError, "Hash mismatch for #{relative_path}" unless actual == expected
    end

    def decode_hash(value)
      Base64.strict_decode64(value)
    rescue ArgumentError
      raise IntegrityError, "Invalid Base64 hash for #{relative_path}"
    end

    def ensure_contained!(candidate, allow_root: false)
      unless (allow_root && candidate == @directory) || candidate.to_s.start_with?(@directory.to_s + File::SEPARATOR)
        raise InvalidPackage, "Asset escapes DCP directory: #{relative_path.inspect}"
      end
    end
  end
end
