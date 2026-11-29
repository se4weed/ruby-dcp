# frozen_string_literal: true
require 'openssl'
require 'time'
require_relative 'xml'
require_relative 'content_key'
require_relative 'key_set'

module DCP
  class KDM
    ETM = 'http://www.smpte-ra.org/schemas/430-3/2006/ETM'
    KDM_NS = 'http://www.smpte-ra.org/schemas/430-1/2006/KDM'
    ENC = 'http://www.w3.org/2001/04/xmlenc#'
    DS = 'http://www.w3.org/2000/09/xmldsig#'
    MAGIC = ['f1dc124460169a0e85bc300642f866ab'].pack('H*').freeze
    attr_reader :id, :title, :cpl_id, :recipient_subject, :recipient_issuer, :recipient_serial,
                :not_before, :not_after, :key_ids

    def self.open(path) = new(File.binread(path))

    def initialize(xml)
      root = read_root(xml)
      public_node = XML.child(root, 'AuthenticatedPublic')
      extensions = XML.child(public_node, 'RequiredExtensions')
      info = XML.child(extensions, 'KDMRequiredExtensions', namespace: KDM_NS)
      private_node = XML.child(root, 'AuthenticatedPrivate')

      @id = XML.id(public_node, 'MessageId')
      @cpl_id = XML.id(info, 'CompositionPlaylistId')
      @title = XML.text(info, 'ContentTitleText').freeze
      @not_before = parse_time(XML.text(info, 'ContentKeysNotValidBefore')).freeze
      @not_after = parse_time(XML.text(info, 'ContentKeysNotValidAfter')).freeze
      @key_types = read_key_types(info)
      @key_ids = @key_types.keys.freeze
      @encrypted = read_encrypted_keys(private_node)

      read_recipient(info)
      validate_metadata!
      freeze
    rescue ArgumentError => e
      raise InvalidXML, e.message
    end

    def signature_verified? = false
    # Informational comparison only. This is NOT a DCI Security Manager's playback decision.
    def active_at?(time) = time >= not_before && time < not_after

    def decrypt(private_key:, password: nil)
      key = read_private_key(private_key, password)
      keys = @encrypted.map do |ciphertext|
        block = key.decrypt(ciphertext, {'rsa_padding_mode' => 'oaep', 'rsa_oaep_md' => 'sha1', 'rsa_mgf1_md' => 'sha1'})
        parse_block(block)
      end

      raise DecryptionError, 'Public and decrypted key IDs differ' unless keys.map(&:id).sort == key_ids.sort

      KeySet.new(cpl_id, keys)
    rescue OpenSSL::PKey::PKeyError, OpenSSL::OpenSSLError => e
      raise DecryptionError, "Cannot decrypt KDM: #{e.message}"
    end

    private

    def read_root(xml)
      root = XML.parse(xml)

      unless root.name == 'DCinemaSecurityMessage' && root.namespace == ETM
        raise UnsupportedFormat, 'Expected SMPTE DCinemaSecurityMessage'
      end

      root
    end

    def read_recipient(info)
      recipient = XML.child(info, 'Recipient')
      serial = XML.child(recipient, 'X509IssuerSerial')

      @recipient_subject = XML.text(recipient, 'X509SubjectName').freeze
      @recipient_issuer = XML.text(serial, 'X509IssuerName', namespace: DS).freeze
      @recipient_serial = XML.text(serial, 'X509SerialNumber', namespace: DS).freeze
    end

    def read_key_types(info)
      entries = XML.children(XML.child(info, 'KeyIdList'), 'TypedKeyId')
      pairs = entries.map { |entry| [XML.id(entry, 'KeyId'), XML.text(entry, 'KeyType').freeze] }
      types = pairs.to_h

      raise InvalidXML, 'Duplicate key ID in KDM' unless types.size == pairs.size

      types.freeze
    end

    def read_encrypted_keys(private_node)
      entries = XML.children(private_node, 'EncryptedKey', namespace: ENC)
      entries.map do |entry|
        validate_encryption_method!(entry)

        cipher = XML.child(entry, 'CipherData')
        text = XML.text(cipher, 'CipherValue').gsub(/\s/, '')
        Base64.strict_decode64(text).freeze
      end.freeze
    end

    def validate_encryption_method!(entry)
      method = XML.child(entry, 'EncryptionMethod')
      digest = XML.child(method, 'DigestMethod', required: false, namespace: DS)

      unless method.attributes['Algorithm'] == 'http://www.w3.org/2001/04/xmlenc#rsa-oaep-mgf1p'
        raise UnsupportedFormat, 'Only RSA-OAEP-MGF1P is supported'
      end
      if digest && digest.attributes['Algorithm'] != 'http://www.w3.org/2000/09/xmldsig#sha1'
        raise UnsupportedFormat, 'Only SHA-1 OAEP digest is supported'
      end
    end

    def validate_metadata!
      raise InvalidXML, 'Invalid KDM time window' unless not_before < not_after
      raise InvalidXML, 'KDM key count mismatch' if @encrypted.empty? || @encrypted.size != key_ids.size
    end

    def read_private_key(value, password)
      key = value.is_a?(OpenSSL::PKey::RSA) ? value : OpenSSL::PKey.read(value, password)

      unless key.is_a?(OpenSSL::PKey::RSA) && key.private?
        raise DecryptionError, 'An RSA private key is required'
      end

      key
    end

    def parse_time(value)
      unless value.match?(/\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:Z|[+-]\d\d:\d\d)\z/)
        raise InvalidXML, 'KDM timestamps must include an explicit UTC offset'
      end

      Time.iso8601(value)
    end

    def block_uuid(bytes) = XML.uuid(bytes.unpack1('H*').unpack('A8A4A4A4A12').join('-'))

    def parse_block(block)
      raise UnsupportedFormat, 'Only SMPTE 138-byte key blocks are supported' unless block.bytesize == 138
      raise DecryptionError, 'Incorrect key block structure ID' unless block.byteslice(0, 16) == MAGIC

      content_key = ContentKey.new(
        id: block_uuid(block.byteslice(56, 16)),
        type: block.byteslice(52, 4),
        cpl_id: block_uuid(block.byteslice(36, 16)),
        not_before: parse_time(block.byteslice(72, 25)),
        not_after: parse_time(block.byteslice(97, 25)),
        bytes: block.byteslice(122, 16)
      )

      validate_content_key!(content_key)
      content_key
    end

    def validate_content_key!(key)
      unless key.cpl_id == cpl_id && key.not_before == not_before &&
             key.not_after == not_after && @key_types[key.id] == key.type
        raise DecryptionError, 'Public and decrypted KDM fields disagree'
      end
    end
  end
end
