# frozen_string_literal: true
require_relative 'test_helper'
require 'open3'
require 'rbconfig'
require 'json'

class CLITest < Minitest::Test
  include Fixtures

  def run_cli(*args)
    base = File.expand_path('..', __dir__)
    Open3.capture3(RbConfig.ruby, '-I', File.join(base, 'lib'), File.join(base, 'exe/dcp-info'), *args)
  end

  def test_reports_verified_timeline_as_json
    package_fixture
    stdout, stderr, status = run_cli('--verify', @directory.to_s)
    assert status.success?, stderr
    result = JSON.parse(stdout)
    assert result.fetch('checksum_verified')
    assert_equal '3/1', result['compositions'][0]['duration_seconds']
    assert_equal '1/1', result['compositions'][0]['reels'][1]['timeline_start']
  end

  def test_bad_input_reports_error_without_backtrace
    stdout, stderr, status = run_cli('/not-a-ruby-dcp-package')
    refute status.success?
    assert_empty stdout
    assert_match(/dcp-info:/, stderr)
    refute_match(/from .*\.rb/, stderr)
  end
end
