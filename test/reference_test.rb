# frozen_string_literal: true
require_relative 'test_helper'

# Optional, pinned public integration data. No network access during tests.
class ReferenceTest < Minitest::Test
  REFERENCE = Pathname.new(__dir__).join('../tmp/reference').expand_path

  def test_real_smpte_dcp
    directory = REFERENCE.join('smpte')
    skip 'Run ruby examples/fetch_reference.rb for public integration fixtures' unless directory.directory?
    package = DCP.open(directory, verify: true)
    assert_equal :smpte, package.standard
    assert_equal 'A Test DCP', package.compositions.first.title
    assert_equal Rational(1), package.compositions.first.duration_seconds
    plan = package.playback_plan
    assert_equal %i[picture sound], plan.first.tracks.map { |track| track.track.type }
    assert_equal 31_648, plan.first.picture.path.size
    assert_equal 881_326, plan.first.sound.path.size
    refute_empty package.compositions.first.reels.first.metadata_xml
  end

  def test_real_interop_dcp
    directory = REFERENCE.join('interop')
    skip 'Run ruby examples/fetch_reference.rb for public integration fixtures' unless directory.directory?
    package = DCP.open(directory, verify: true)
    assert_equal :interop, package.standard
    assert_equal Rational(1), package.playback_plan.first.duration_seconds
    assert_equal 24, package.compositions.first.reels.first.picture.duration
  end

  def test_real_kdm_matches_upstream_expected_keys
    path = REFERENCE.join('kdm').glob('kdm_*.xml').first
    skip 'Run ruby examples/fetch_reference.rb for public integration fixtures' unless path
    kdm = DCP::KDM.open(path)
    keys = kdm.decrypt(private_key: REFERENCE.join('kdm/private.key').binread)
    assert_equal 'eece17de-77e8-4a55-9347-b6bab5724b9f', kdm.cpl_id
    assert_equal 2, keys.size
    assert_equal '8a2729c3e5b65c45d78305462104c3fb', keys['4ac4f922-8239-4831-b23b-31426d0542c4'].bytes.unpack1('H*')
    assert_equal '5327fb7ec2e807bd57059615bf8a169d', keys['73baf5de-e195-4542-ab28-8a465f7d4079'].bytes.unpack1('H*')
    refute kdm.signature_verified?
  end
end
