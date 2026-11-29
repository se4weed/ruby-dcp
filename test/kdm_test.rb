# frozen_string_literal: true
require_relative 'test_helper'

class KDMTest < Minitest::Test
  include Fixtures
  BEFORE = '2027-02-20T00:00:00+09:00'
  AFTER = '2027-02-21T00:00:00+09:00'

  def rsa = self.class.instance_variable_get(:@rsa) || self.class.instance_variable_set(:@rsa, OpenSSL::PKey::RSA.new(2048))
  def key_bytes(n) = [n].pack('C') * 16
  def uuid_bytes(n) = [uuid(n).delete('-')].pack('H*')

  def kdm_xml(entries: [[8, 'MDIK'], [9, 'MDAK']])
    encrypted = entries.map do |n, type|
      block = DCP::KDM::MAGIC + ("\x00" * 20) + uuid_bytes(1) + type + uuid_bytes(n) + BEFORE + AFTER + key_bytes(n)
      cipher = rsa.public_key.encrypt(block, {'rsa_padding_mode' => 'oaep', 'rsa_oaep_md' => 'sha1', 'rsa_mgf1_md' => 'sha1'})
      "<enc:EncryptedKey><enc:EncryptionMethod Algorithm=\"http://www.w3.org/2001/04/xmlenc#rsa-oaep-mgf1p\"><ds:DigestMethod Algorithm=\"http://www.w3.org/2000/09/xmldsig#sha1\"/></enc:EncryptionMethod><enc:CipherData><enc:CipherValue>#{Base64.strict_encode64(cipher)}</enc:CipherValue></enc:CipherData></enc:EncryptedKey>"
    end.join
    <<~XML
      <DCinemaSecurityMessage xmlns="#{DCP::KDM::ETM}" xmlns:k="#{DCP::KDM::KDM_NS}" xmlns:enc="#{DCP::KDM::ENC}" xmlns:ds="#{DCP::KDM::DS}">
        <AuthenticatedPublic><MessageId>#{urn(10)}</MessageId><RequiredExtensions><k:KDMRequiredExtensions>
          <k:Recipient><k:X509IssuerSerial><ds:X509IssuerName>CN=Test</ds:X509IssuerName><ds:X509SerialNumber>1</ds:X509SerialNumber></k:X509IssuerSerial><k:X509SubjectName>CN=Player</k:X509SubjectName></k:Recipient>
          <k:CompositionPlaylistId>#{urn(1)}</k:CompositionPlaylistId><k:ContentTitleText>Test</k:ContentTitleText>
          <k:ContentKeysNotValidBefore>#{BEFORE}</k:ContentKeysNotValidBefore><k:ContentKeysNotValidAfter>#{AFTER}</k:ContentKeysNotValidAfter>
          <k:KeyIdList>#{entries.map { |n,type| "<k:TypedKeyId><k:KeyType>#{type}</k:KeyType><k:KeyId>#{urn(n)}</k:KeyId></k:TypedKeyId>" }.join}</k:KeyIdList>
        </k:KDMRequiredExtensions></RequiredExtensions></AuthenticatedPublic>
        <AuthenticatedPrivate>#{encrypted}</AuthenticatedPrivate>
      </DCinemaSecurityMessage>
    XML
  end

  def test_public_metadata
    kdm = DCP::KDM.new(kdm_xml)
    assert_equal 'CN=Player', kdm.recipient_subject
    assert_equal '1', kdm.recipient_serial
    assert_equal [uuid(8), uuid(9)], kdm.key_ids
    refute kdm.signature_verified?
  end

  def test_decrypt_and_match_expected_aes_bytes
    keys = DCP::KDM.new(kdm_xml).decrypt(private_key: rsa.to_pem)
    assert_equal 2, keys.size
    assert_equal key_bytes(8), keys[uuid(8)].bytes
    assert_equal 'MDIK', keys[uuid(8)].type
    assert_equal uuid(1), keys.cpl_id
    refute_includes keys[uuid(8)].inspect, key_bytes(8)
  end

  def test_keys_resolve_to_composition
    package_fixture(encrypted: true)
    composition = DCP.open(@directory).compositions.first
    keys = DCP::KDM.new(kdm_xml).decrypt(private_key: rsa)
    assert_equal({uuid(8) => key_bytes(8), uuid(9) => key_bytes(9)}, keys.for_composition(composition))
  end

  def test_other_composition_rejected
    package_fixture(encrypted: true)
    mutate('composition.xml') { |s| s.sub(urn(1), urn(99)) }
    composition = DCP::Composition.open(@directory.join('composition.xml'))
    keys = DCP::KDM.new(kdm_xml).decrypt(private_key: rsa)
    assert_raises(DCP::DecryptionError) { keys.for_composition(composition) }
  end

  def test_swapped_picture_and_sound_keys_rejected
    package_fixture(encrypted: true)
    mutate('composition.xml') do |s|
      s.gsub(urn(8), urn(99)).gsub(urn(9), urn(8)).gsub(urn(99), urn(9))
    end
    composition = DCP::Composition.open(@directory.join('composition.xml'))
    keys = DCP::KDM.new(kdm_xml).decrypt(private_key: rsa)
    assert_raises(DCP::DecryptionError) { keys.for_composition(composition) }
  end

  def test_reusing_picture_key_for_sound_rejected
    package_fixture(encrypted: true)
    mutate('composition.xml') { |s| s.gsub(urn(9), urn(8)) }
    composition = DCP::Composition.open(@directory.join('composition.xml'))
    keys = DCP::KDM.new(kdm_xml).decrypt(private_key: rsa)
    assert_raises(DCP::DecryptionError) { keys.for_composition(composition) }
  end

  %w[MainSubtitle MainClosedCaption].each do |kind|
    define_method("test_#{kind}_requires_subtitle_key_type") do
      package_fixture(encrypted: true)
      mutate('composition.xml') do |s|
        s.sub('</AssetList>', track_xml(kind, 11, 12, 0, 24) + '</AssetList>')
      end
      composition = DCP::Composition.open(@directory.join('composition.xml'))
      keys = DCP::KDM.new(kdm_xml(entries: [[8, 'MDIK'], [9, 'MDAK'], [12, 'MDSK']])).decrypt(private_key: rsa)
      assert_equal key_bytes(12), keys.for_composition(composition)[uuid(12)]
      wrong_keys = DCP::KDM.new(kdm_xml(entries: [[8, 'MDIK'], [9, 'MDAK'], [12, 'MDIK']])).decrypt(private_key: rsa)
      assert_raises(DCP::DecryptionError) { wrong_keys.for_composition(composition) }
    end
  end

  def test_unencrypted_composition_needs_no_keys
    package_fixture
    composition = DCP.open(@directory).compositions.first
    keys = DCP::KDM.new(kdm_xml).decrypt(private_key: rsa)
    assert_empty keys.for_composition(composition)
  end

  def test_wrong_private_key
    assert_raises(DCP::DecryptionError) { DCP::KDM.new(kdm_xml).decrypt(private_key: OpenSSL::PKey::RSA.new(2048)) }
  end

  def test_public_key_is_not_a_private_key
    assert_raises(DCP::DecryptionError) { DCP::KDM.new(kdm_xml).decrypt(private_key: rsa.public_key) }
  end

  def test_tampered_public_period_rejected
    xml = kdm_xml.sub("<k:ContentKeysNotValidAfter>#{AFTER}", '<k:ContentKeysNotValidAfter>2030-02-21T00:00:00+09:00')
    assert_raises(DCP::DecryptionError) { DCP::KDM.new(xml).decrypt(private_key: rsa) }
  end

  def test_tampered_cpl_rejected
    xml = kdm_xml.sub("<k:CompositionPlaylistId>#{urn(1)}", "<k:CompositionPlaylistId>#{urn(99)}")
    assert_raises(DCP::DecryptionError) { DCP::KDM.new(xml).decrypt(private_key: rsa) }
  end

  def test_time_comparison_and_expired_decryption
    kdm = DCP::KDM.new(kdm_xml)
    refute kdm.active_at?(Time.iso8601('2026-11-29T00:00:00+09:00'))
    assert kdm.active_at?(Time.iso8601(BEFORE))
    refute kdm.active_at?(Time.iso8601(AFTER))
    assert_equal 2, kdm.decrypt(private_key: rsa).size
  end

  def test_unsupported_encryption_method
    assert_raises(DCP::UnsupportedFormat) { DCP::KDM.new(kdm_xml.sub('rsa-oaep-mgf1p', 'aes256-cbc')) }
  end

  def test_invalid_base64
    assert_raises(DCP::InvalidXML) { DCP::KDM.new(kdm_xml.sub(/<enc:CipherValue>[^<]+/, '<enc:CipherValue>!')) }
  end

  def test_missing_key
    keys = DCP::KDM.new(kdm_xml).decrypt(private_key: rsa)
    assert_raises(DCP::MissingAsset) { keys[uuid(99)] }
  end
end
