# frozen_string_literal: true
$LOAD_PATH.unshift File.expand_path('../lib', __dir__)
require 'dcp'
require 'minitest/autorun'
require 'tmpdir'
require 'fileutils'

module Fixtures
  def uuid(n) = format('00000000-0000-4000-8000-%012d', n)
  def urn(n) = "urn:uuid:#{uuid(n)}"

  def package_fixture(standard: :smpte, hash_algorithm: :sha1, rate: '24 1', encrypted: false)
    @directory = Pathname.new(Dir.mktmpdir('ruby-dcp-')).realpath
    @standard = standard
    @hash_algorithm = hash_algorithm
    @rate = rate
    @encrypted = encrypted
    @directory.join('video.mxf').binwrite('synthetic picture fixture, not MXF')
    @directory.join('audio.mxf').binwrite('synthetic sound fixture, not MXF')
    cpl = <<~XML
      <CompositionPlaylist xmlns="#{ns('CompositionPlaylist')}">
        <Id>#{urn(1)}</Id><ContentTitleText>A &amp; B</ContentTitleText><ContentKind>short</ContentKind>
        <ReelList>
          #{reel_xml(6, 0, 24)}
          #{reel_xml(7, 48, 48)}
        </ReelList>
      </CompositionPlaylist>
    XML
    @directory.join('composition.xml').write(cpl)
    rebuild_metadata
    @directory
  end

  def ns(root)
    DCP::XML::NAMESPACES.fetch(root).key(@standard)
  end

  def reel_xml(id, entry, duration)
    <<~XML
      <Reel><Id>#{urn(id)}</Id><AssetList>
        #{track_xml('MainPicture', 3, 8, entry, duration)}
        #{track_xml('MainSound', 4, 9, entry, duration)}
      </AssetList></Reel>
    XML
  end

  def track_xml(kind, id, key_id, entry, duration)
    <<~XML
      <#{kind}><Id>#{urn(id)}</Id><EditRate>#{@rate}</EditRate><IntrinsicDuration>96</IntrinsicDuration>
        <EntryPoint>#{entry}</EntryPoint><Duration>#{duration}</Duration>
        #{@encrypted ? "<KeyId>#{urn(key_id)}</KeyId>" : ''}
      </#{kind}>
    XML
  end

  def rebuild_metadata(extra_items: [])
    items = [[1, 'composition.xml', 'text/xml'], [3, 'video.mxf', 'application/mxf'], [4, 'audio.mxf', 'application/mxf']] + extra_items
    digest = @hash_algorithm == :sha256 ? Digest::SHA256 : Digest::SHA1
    algorithm = @hash_algorithm == :sha256 ? '<HashAlgorithm Algorithm="http://www.w3.org/2001/04/xmlenc#sha256"/>' : ''
    @directory.join('packing.xml').write(<<~XML)
      <PackingList xmlns="#{ns('PackingList')}"><Id>#{urn(2)}</Id><AssetList>
      #{items.map { |id, name, type| "<Asset><Id>#{urn(id)}</Id><Hash>#{Base64.strict_encode64(digest.file(@directory.join(name)).digest)}</Hash>#{algorithm}<Size>#{@directory.join(name).size}</Size><Type>#{type}</Type><OriginalFileName>#{name}</OriginalFileName></Asset>" }.join}
      </AssetList></PackingList>
    XML
    @directory.join('ASSETMAP.xml').write(<<~XML)
      <AssetMap xmlns="#{ns('AssetMap')}"><Id>#{urn(5)}</Id><VolumeCount>1</VolumeCount><AssetList>
      #{([[2, 'packing.xml', 'text/xml']] + items).map { |id, name, _type| "<Asset><Id>#{urn(id)}</Id>#{id == 2 ? '<PackingList>true</PackingList>' : ''}<ChunkList><Chunk><Path>#{name}</Path><VolumeIndex>1</VolumeIndex><Offset>0</Offset><Length>#{@directory.join(name).size}</Length></Chunk></ChunkList></Asset>" }.join}
      </AssetList></AssetMap>
    XML
  end

  def mutate(file, &block)
    path = @directory.join(file)
    path.write(block.call(path.read))
  end

  def teardown
    FileUtils.remove_entry(@directory) if @directory&.exist?
    super
  end
end
