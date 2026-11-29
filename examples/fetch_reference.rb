# frozen_string_literal: true
# Public libdcp test fixtures only, NOT production content/keys.
require 'net/http'
require 'pathname'
require 'fileutils'
require 'digest'
COMMIT = '277f5ff221b073a88111013612d6441928924cbc'
FILES = [["test/ref/DCP/dcp_test1/ASSETMAP.xml", "smpte/ASSETMAP.xml", "dc811f79114810ec790d578506a5f62050333c8f"], ["test/ref/DCP/dcp_test1/VOLINDEX.xml", "smpte/VOLINDEX.xml", "f66c004afae2ea4df20a6359a11295860d5ede58"], ["test/ref/DCP/dcp_test1/audio.mxf", "smpte/audio.mxf", "1f5f798702ab0e62d3f4e19ab345f3447684d5ed"], ["test/ref/DCP/dcp_test1/cpl_6affb8ee-0020-4dff-a53c-17652f6358ab.xml", "smpte/cpl_6affb8ee-0020-4dff-a53c-17652f6358ab.xml", "26d410709f8905f01e35900c0ad5c5dd4d0ae995"], ["test/ref/DCP/dcp_test1/pkl_d199d58b-5ef8-4d49-b270-07e590ccb280.xml", "smpte/pkl_d199d58b-5ef8-4d49-b270-07e590ccb280.xml", "6a1392f39db559210791ac1cf5c98a11d8a5ceea"], ["test/ref/DCP/dcp_test1/video.mxf", "smpte/video.mxf", "cd0e43af2b388323a81742bf0eaeff9d539b89a8"], ["test/ref/DCP/dcp_test7/ASSETMAP", "interop/ASSETMAP", "e52b4b11ef22ddd51401347644edaa369f6f0891"], ["test/ref/DCP/dcp_test7/VOLINDEX", "interop/VOLINDEX", "907d8fd191566385565d2892dfec4d6688e604c3"], ["test/ref/DCP/dcp_test7/audio.mxf", "interop/audio.mxf", "1f5f798702ab0e62d3f4e19ab345f3447684d5ed"], ["test/ref/DCP/dcp_test7/cpl_6affb8ee-0020-4dff-a53c-17652f6358ab.xml", "interop/cpl_6affb8ee-0020-4dff-a53c-17652f6358ab.xml", "13aecd8ab2b7a0bcbb10439d3cb664878b6ab7c7"], ["test/ref/DCP/dcp_test7/pkl_d199d58b-5ef8-4d49-b270-07e590ccb280.xml", "interop/pkl_d199d58b-5ef8-4d49-b270-07e590ccb280.xml", "9d2511090ee6d45f9832accef55ea1392648948f"], ["test/ref/DCP/dcp_test7/video.mxf", "interop/video.mxf", "cd0e43af2b388323a81742bf0eaeff9d539b89a8"], ["test/data/kdm_TONEPLATES-SMPTE-ENC_.smpte-430-2.ROOT.NOT_FOR_PRODUCTION_20130706_20230702_CAR_OV_t1_8971c838.xml", "kdm/kdm_TONEPLATES-SMPTE-ENC_.smpte-430-2.ROOT.NOT_FOR_PRODUCTION_20130706_20230702_CAR_OV_t1_8971c838.xml", "20905f4e2483c6bc6c01377cc99090baad364e60"], ["test/data/private.key", "kdm/private.key", "0e512223f1da8043f1300a4a63cee46b004c6050"], ["COPYING", "COPYING", "d60c31a97a544b53039088d14fe9114583c0efc3"]].freeze
out = Pathname.new(__dir__).join('../tmp/reference').expand_path
FILES.each do |remote, local, expected_blob|
  uri = URI("https://raw.githubusercontent.com/cth103/libdcp/#{COMMIT}/#{remote}")
  response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 10, read_timeout: 20) { |http| http.get(uri.request_uri) }
  abort "Download failed: #{remote}: #{response.code}" unless response.is_a?(Net::HTTPSuccess)
  data = response.body.b
  actual = Digest::SHA1.hexdigest("blob #{data.bytesize}\0" + data)
  abort "Upstream blob hash mismatch: #{remote}" unless actual == expected_blob
  target = out.join(local)
  FileUtils.mkdir_p(target.dirname)
  target.binwrite(data)
  puts "#{local}: #{data.bytesize} bytes"
end
out.join('UPSTREAM').write("libdcp #{COMMIT}\nhttps://github.com/cth103/libdcp/tree/#{COMMIT}\n")
