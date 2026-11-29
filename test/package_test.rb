# frozen_string_literal: true
require_relative 'test_helper'

class PackageTest < Minitest::Test
  include Fixtures

  def test_smpte_package_and_metadata
    package_fixture
    package = DCP.open(@directory, verify: true)
    assert_equal :smpte, package.standard
    assert_equal uuid(5), package.id
    assert_equal [uuid(2)], package.packing_list_ids
    assert_equal 'A & B', package.compositions.first.title
    assert_equal @directory.join('video.mxf'), package.asset(urn(3)).path
    assert_equal 'application/mxf', package.asset(uuid(3)).media_type
  end

  def test_interop_assetmap_without_extension
    package_fixture(standard: :interop)
    File.rename(@directory.join('ASSETMAP.xml'), @directory.join('ASSETMAP'))
    assert_equal :interop, DCP.open(@directory, verify: true).compositions.first.standard
  end

  def test_prefixed_xml
    package_fixture
    %w[ASSETMAP.xml packing.xml composition.xml].each do |name|
      mutate(name) do |s|
        s.sub('xmlns=', 'xmlns:p=').gsub(/<(\/?)([A-Za-z][\w]*)/, '<\1p:\2')
      end
    end
    assert_equal 'A & B', DCP.open(@directory).compositions.first.title
  end

  def test_exact_reel_timeline_and_entry_points
    package_fixture
    plan = DCP.open(@directory).playback_plan
    assert_equal [Rational(0), Rational(1)], plan.map(&:timeline_start)
    assert_equal [Rational(1), Rational(2)], plan.map(&:duration_seconds)
    assert_equal Rational(2), plan.last.picture.start_seconds
    assert_equal Rational(3), plan.last.timeline_end
    assert_equal @directory.join('audio.mxf'), plan.first.sound.path
  end

  def test_fractional_edit_rate_is_not_rounded
    package_fixture(rate: '24000 1001')
    composition = DCP.open(@directory).compositions.first
    assert_equal Rational(3003, 1000), composition.duration_seconds
  end

  def test_omitted_entry_point_and_duration
    package_fixture
    mutate('composition.xml') { |s| s.gsub(/<EntryPoint>.*?<\/EntryPoint>|<Duration>.*?<\/Duration>/, '') }
    track = DCP.open(@directory).compositions.first.reels.first.picture
    assert_equal 0, track.entry_point
    assert_equal 96, track.duration
    assert_equal Rational(4), track.duration_seconds
  end

  def test_encrypted_tracks_and_key_ids
    package_fixture(encrypted: true)
    composition = DCP.open(@directory).compositions.first
    assert composition.encrypted?
    assert_equal [uuid(8), uuid(9)], composition.key_ids
    assert_equal uuid(8), DCP.open(@directory).playback_plan.first.picture.key_id
  end

  def test_sha256_pkl
    package_fixture(hash_algorithm: :sha256)
    assert DCP.open(@directory).verify!
  end

  def add_shared_packing_list
    xml = @directory.join('packing.xml').read.sub(urn(2), urn(12))
    xml = yield(xml) if block_given?
    @directory.join('packing2.xml').write(xml)
    mutate('ASSETMAP.xml') do |s|
      s.sub('</AssetList>', <<~XML)
        <Asset><Id>#{urn(12)}</Id><PackingList>true</PackingList><ChunkList><Chunk>
          <Path>packing2.xml</Path><Length>#{@directory.join('packing2.xml').size}</Length>
        </Chunk></ChunkList></Asset></AssetList>
      XML
    end
  end

  def test_multiple_pkls_can_share_assets
    package_fixture
    add_shared_packing_list
    package = DCP.open(@directory, verify: true)
    assert_equal [uuid(2), uuid(12)], package.packing_list_ids
    assert_equal 2, package.playback_plan.size
  end

  def test_shared_asset_hashes_can_use_different_algorithms
    package_fixture
    add_shared_packing_list do |xml|
      document = REXML::Document.new(xml)
      document.root.elements['AssetList'].elements.each do |entry|
        item_path = @directory.join(entry.elements['OriginalFileName'].text)
        entry.elements['Hash'].text = Base64.strict_encode64(Digest::SHA256.file(item_path).digest)
        entry.add_element('HashAlgorithm', {'Algorithm' => 'http://www.w3.org/2001/04/xmlenc#sha256'})
      end
      document.to_s
    end
    assert DCP.open(@directory, verify: true)
  end

  def test_shared_asset_checks_every_pkl_hash
    package_fixture
    add_shared_packing_list do |xml|
      xml.sub(/<Hash>[^<]+/, "<Hash>#{Base64.strict_encode64('wrong hash')}")
    end
    assert_raises(DCP::IntegrityError) { DCP.open(@directory, verify: true) }
  end

  def test_shared_asset_checks_every_pkl_size
    package_fixture
    add_shared_packing_list { |xml| xml.sub(/<Size>\d+/, '<Size>0') }
    assert_raises(DCP::IntegrityError) { DCP.open(@directory, verify: true) }
  end

  def test_duplicate_asset_within_one_pkl_rejected
    package_fixture
    mutate('packing.xml') do |s|
      s.sub('</AssetList>', s.match(/<Asset>.*?<\/Asset>/m)[0] + '</AssetList>')
    end
    error = assert_raises(DCP::InvalidPackage) { DCP.open(@directory) }
    assert_includes error.message, 'Duplicate asset ID in PKL'
  end

  def test_corrupt_media_hash
    package_fixture
    mutate('video.mxf') { |s| s.sub('synthetic', 'Synthetic') }
    assert_raises(DCP::IntegrityError) { DCP.open(@directory).verify! }
  end

  def test_corrupt_media_size
    package_fixture
    @directory.join('audio.mxf').open('ab') { |io| io.write('extra') }
    assert_raises(DCP::IntegrityError) { DCP.open(@directory, verify: true) }
  end

  def test_unlisted_media_cannot_pass_verification
    package_fixture
    mutate('packing.xml') do |s|
      s.sub(/<Asset><Id>#{Regexp.escape(urn(3))}<\/Id>.*?<\/Asset>/m, '')
    end
    mutate('ASSETMAP.xml') do |s|
      s.sub(/<Length>\d+<\/Length>/, "<Length>#{@directory.join('packing.xml').size}</Length>")
    end
    mutate('video.mxf') { |s| s.sub('synthetic', 'Synthetic') }

    package = DCP.open(@directory)
    assert package.validate!
    error = assert_raises(DCP::IntegrityError) { package.verify! }
    assert_includes error.message, 'not listed in any PKL'
    assert_raises(DCP::IntegrityError) { DCP.open(@directory, verify: true) }
    assert_raises(DCP::IntegrityError) { package.asset(uuid(3)).verify! }
  end

  def test_missing_xml_subtitle_can_be_inspected_but_not_planned
    package_fixture
    @directory.join('subtitle.xml').write('<DCSubtitle/>')
    mutate('composition.xml') do |s|
      s.sub('</AssetList>', track_xml('MainSubtitle', 11, 12, 0, 24) + '</AssetList>')
    end
    rebuild_metadata(extra_items: [[11, 'subtitle.xml', 'text/xml']])
    assert DCP.open(@directory, verify: true)
    @directory.join('subtitle.xml').delete

    package = DCP.open(@directory)
    assert_equal 'A & B', package.compositions.first.title
    assert_equal uuid(11), package.compositions.first.reels.first.tracks.last.asset_id
    assert_raises(DCP::MissingAsset) { package.playback_plan }
    assert_raises(DCP::MissingAsset) { package.validate! }
    assert_raises(DCP::MissingAsset) { package.verify! }
    assert_raises(DCP::MissingAsset) { DCP.open(@directory, verify: true) }
  end

  def test_missing_only_cpl_still_rejects_package
    package_fixture
    @directory.join('composition.xml').delete
    error = assert_raises(DCP::InvalidPackage) { DCP.open(@directory) }
    assert_includes error.message, 'No CPL found'
  end

  def test_missing_media_can_be_inspected_but_not_planned
    package_fixture
    @directory.join('video.mxf').delete
    package = DCP.open(@directory)
    assert_equal 'A & B', package.compositions.first.title
    assert_raises(DCP::MissingAsset) { package.playback_plan }
    assert_raises(DCP::MissingAsset) { package.validate! }
  end

  def test_missing_reference
    package_fixture
    mutate('composition.xml') { |s| s.gsub(urn(3), urn(99)) }
    assert_raises(DCP::MissingAsset) { DCP.open(@directory).playback_plan }
  end

  def test_bad_namespace
    package_fixture
    mutate('composition.xml') { |s| s.sub(ns('CompositionPlaylist'), 'urn:wrong') }
    assert_raises(DCP::UnsupportedFormat) { DCP.open(@directory) }
  end

  def test_foreign_namespace_does_not_supply_required_field
    package_fixture
    mutate('composition.xml') { |s| s.gsub('ContentTitleText', 'evil:ContentTitleText').sub('<CompositionPlaylist ', '<CompositionPlaylist xmlns:evil="urn:evil" ') }
    assert_raises(DCP::InvalidXML) { DCP.open(@directory) }
  end

  def test_duplicate_required_field
    package_fixture
    mutate('composition.xml') { |s| s.sub('</ContentTitleText>', '</ContentTitleText><ContentTitleText>other</ContentTitleText>') }
    assert_raises(DCP::InvalidXML) { DCP.open(@directory) }
  end

  def test_duplicate_asset_id
    package_fixture
    mutate('ASSETMAP.xml') { |s| s.sub(urn(4), urn(3)) }
    assert_raises(DCP::InvalidPackage) { DCP.open(@directory) }
  end

  def test_zero_edit_rate
    package_fixture(rate: '24 0')
    assert_raises(DCP::InvalidXML) { DCP.open(@directory) }
  end

  def test_out_of_bounds_track
    package_fixture
    mutate('composition.xml') { |s| s.sub('<EntryPoint>48</EntryPoint>', '<EntryPoint>90</EntryPoint>') }
    assert_raises(DCP::InvalidPackage) { DCP.open(@directory) }
  end

  def test_negative_duration
    package_fixture
    mutate('composition.xml') { |s| s.sub('<Duration>24</Duration>', '<Duration>-1</Duration>') }
    assert_raises(DCP::InvalidXML) { DCP.open(@directory) }
  end

  def test_picture_sound_duration_mismatch
    package_fixture
    mutate('composition.xml') { |s| s.sub('<Duration>24</Duration>', '<Duration>23</Duration>') }
    assert_raises(DCP::InvalidPackage) { DCP.open(@directory) }
  end

  %w[MainSubtitle MainClosedCaption].each do |kind|
    define_method("test_#{kind}_cannot_exceed_reel_duration") do
      package_fixture
      mutate('composition.xml') do |s|
        s.sub('</AssetList>', track_xml(kind, 11, 12, 0, 96) + '</AssetList>')
      end
      error = assert_raises(DCP::InvalidPackage) { DCP.open(@directory) }
      assert_includes error.message, 'duration exceeds reel duration'
    end

    define_method("test_#{kind}_duration_uses_seconds_and_allows_shorter_intervals") do
      package_fixture
      original = @directory.join('composition.xml').read
      [12, 24].each do |duration|
        # Nonzero source entry point must not be treated as a timeline offset.
        track = track_xml(kind, 11, 12, 48, duration * 2).sub('<EditRate>24 1', '<EditRate>48 1')
        @directory.join('composition.xml').write(original.sub('</AssetList>', track + '</AssetList>'))
        composition = DCP::Composition.open(@directory.join('composition.xml'))
        assert_equal Rational(duration, 24), composition.reels.first.tracks.last.duration_seconds
      end
    end
  end

  def test_multiple_volumes
    package_fixture
    mutate('ASSETMAP.xml') { |s| s.sub('<VolumeCount>1', '<VolumeCount>2') }
    assert_raises(DCP::UnsupportedFormat) { DCP.open(@directory) }
  end

  def test_chunk_offset
    package_fixture
    mutate('ASSETMAP.xml') { |s| s.sub('<Offset>0', '<Offset>1') }
    assert_raises(DCP::UnsupportedFormat) { DCP.open(@directory) }
  end

  def test_multiple_chunks
    package_fixture
    mutate('ASSETMAP.xml') { |s| s.sub('</ChunkList>', '<Chunk><Path>other.mxf</Path></Chunk></ChunkList>') }
    assert_raises(DCP::UnsupportedFormat) { DCP.open(@directory) }
  end

  def test_unsupported_stereoscopic_asset
    package_fixture
    mutate('composition.xml') { |s| s.gsub('MainPicture', 'MainStereoscopicPicture') }
    assert_raises(DCP::UnsupportedFormat) { DCP.open(@directory) }
  end

  def test_traversal_paths
    package_fixture
    ['../outside', '%2e%2e/outside', '/etc/passwd', 'file:///etc/passwd', 'C:\\outside', 'video%00.mxf'].each do |unsafe|
      original = @directory.join('ASSETMAP.xml').read
      mutate('ASSETMAP.xml') { |s| s.sub('<Path>video.mxf</Path>', "<Path>#{unsafe}</Path>") }
      assert_raises(DCP::InvalidPackage, unsafe) { DCP.open(@directory) }
      @directory.join('ASSETMAP.xml').write(original)
    end
  end

  def test_symlink_escape
    package_fixture
    @directory.join('video.mxf').delete
    @directory.join('video.mxf').make_symlink('/etc/hosts')
    assert_raises(DCP::InvalidPackage) { DCP.open(@directory) }
  end

  def test_symlink_parent_with_missing_file
    package_fixture
    @directory.join('outside').make_symlink('/private/tmp')
    mutate('ASSETMAP.xml') { |s| s.sub('<Path>video.mxf</Path>', '<Path>outside/nonexistent-ruby-dcp.mxf</Path>') }
    assert_raises(DCP::InvalidPackage) { DCP.open(@directory) }
  end

  def test_unknown_hash_algorithm
    package_fixture
    mutate('packing.xml') { |s| s.sub('<Hash>', '<HashAlgorithm Algorithm="urn:unknown"/><Hash>') }
    mutate('ASSETMAP.xml') { |s| s.sub(/<Length>\d+<\/Length>/, "<Length>#{@directory.join('packing.xml').size}</Length>") }
    assert_raises(DCP::UnsupportedFormat) { DCP.open(@directory).verify! }
  end

  def test_dtd_rejected
    xml = '<!DOCTYPE x [<!ENTITY boom "expanded">]><x>&boom;</x>'
    assert_raises(DCP::InvalidXML) { DCP::XML.parse(xml) }
    encoded = ('<?xml version="1.0" encoding="UTF-16"?>' + xml).encode('UTF-16')
    assert_raises(DCP::InvalidXML) { DCP::XML.parse(encoded) }
  end

  def test_invalid_xml
    assert_raises(DCP::InvalidXML) { DCP::XML.parse('<broken>') }
  end

  def test_no_assetmap
    @directory = Pathname.new(Dir.mktmpdir)
    assert_raises(DCP::InvalidPackage) { DCP.open(@directory) }
  end

  def test_frozen_public_models
    package_fixture
    package = DCP.open(@directory)
    assert_raises(FrozenError) { package.assets.clear }
    assert_raises(FrozenError) { package.compositions.first.reels.clear }
  end
end
