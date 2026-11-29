# frozen_string_literal: true
require_relative 'asset'
require_relative 'composition'
require_relative 'track_segment'
require_relative 'playback_segment'

module DCP
  class Package
    attr_reader :directory, :id, :standard, :assets, :compositions, :packing_list_ids

    def self.open(directory, verify: false)
      package = new(directory)
      package.verify! if verify
      package
    end

    def initialize(directory)
      @directory = Pathname.new(directory).realpath
      root = read_asset_map
      @standard = XML.standard(root, 'AssetMap')
      @id = XML.id(root)
      @assets = read_assets(root)

      load_packing_lists
      load_compositions
      @assets.each_value(&:freeze)
      @assets.freeze
      @compositions.freeze
      @packing_list_ids.freeze
      freeze
    rescue Errno::ENOENT, Errno::ENOTDIR => e
      raise InvalidPackage, e.message
    end

    def asset(id)
      normalized = XML.uuid(id)
      item = assets[normalized]

      raise MissingAsset, "Asset not in ASSETMAP: #{normalized}" unless item

      item
    end

    def composition(id)
      normalized = XML.uuid(id)
      selected = compositions.find { |candidate| candidate.id == normalized }

      raise MissingAsset, "Composition not found: #{normalized}" unless selected

      selected
    end

    def playback_plan(composition_id = nil)
      selected = select_composition(composition_id)
      position = Rational(0)
      selected.reels.map do |reel|
        resolved = reel.tracks.map { |track| resolve_track(track) }.freeze
        segment = PlaybackSegment.new(reel_id: reel.id, timeline_start: position,
                                      duration_seconds: reel.duration_seconds, tracks: resolved).freeze
        position += reel.duration_seconds
        segment
      end.freeze
    end

    # File presence and timeline checks; does not decode MXF or verify XML signatures.
    def validate!
      assets.each_value do |item|
        raise MissingAsset, "Missing asset: #{item.relative_path}" unless item.exist?
      end
      compositions.each { |c| playback_plan(c.id) }
      true
    end

    # PKL size/hash and ASSETMAP length checks, streaming large files through Digest.
    def verify!
      validate!
      assets.each_value(&:verify!)
      true
    end

    private

    def read_asset_map
      raise InvalidPackage, 'DCP path must be a directory' unless directory.directory?

      candidates = %w[ASSETMAP ASSETMAP.xml].map { |name| directory.join(name) }.select(&:file?)

      raise InvalidPackage, 'Expected exactly one ASSETMAP or ASSETMAP.xml' unless candidates.size == 1

      path = candidates.first.realpath

      unless path.to_s.start_with?(directory.to_s + File::SEPARATOR)
        raise InvalidPackage, 'ASSETMAP symlink escapes package'
      end

      root = XML.read(path)
      XML.standard(root, 'AssetMap')
      volume_count = XML.integer(root, 'VolumeCount', default: 1)

      raise UnsupportedFormat, 'Multi-volume DCP is not supported' unless volume_count == 1

      root
    end

    def read_assets(root)
      items = XML.children(XML.child(root, 'AssetList'), 'Asset').map { |node| Asset.new(node, directory) }
      indexed = items.to_h { |item| [item.id, item] }

      if indexed.size != items.size
        raise InvalidPackage, 'Duplicate asset ID in ASSETMAP'
      end

      indexed
    end

    def select_composition(id)
      return composition(id) if id

      unless compositions.size == 1
        raise InvalidPackage, 'Select a CPL ID when package contains multiple compositions'
      end

      compositions.first
    end

    def resolve_track(track)
      item = asset(track.asset_id)

      raise MissingAsset, "Missing media: #{item.relative_path}" unless item.exist?

      TrackSegment.new(track: track, asset: item).freeze
    end

    def load_packing_lists
      lists = assets.values.select(&:packing_list?)

      raise InvalidPackage, 'ASSETMAP contains no packing list' if lists.empty?

      @packing_list_ids = lists.map do |item|
        root = XML.read(item.path)
        XML.standard(root, 'PackingList')
        pkl_id = XML.id(root)

        raise InvalidPackage, 'PKL ID does not match ASSETMAP' unless pkl_id == item.id

        seen = {}
        XML.children(XML.child(root, 'AssetList'), 'Asset').each do |node|
          asset_id = XML.id(node)
          raise InvalidPackage, "Duplicate asset ID in PKL #{pkl_id}: #{asset_id}" if seen[asset_id]

          seen[asset_id] = true
          asset(asset_id).attach_metadata(node)
        end
        pkl_id
      end
    end

    def load_compositions
      @compositions = assets.values.filter_map do |item|
        next if item.packing_list?
        next unless item.relative_path.downcase.end_with?('.xml') || item.media_type.to_s.include?('xml')
        next unless item.exist?
        root = XML.read(item.path)
        next unless root.name == 'CompositionPlaylist'
        cpl = Composition.new(root, path: item.path)

        raise InvalidPackage, 'CPL ID does not match ASSETMAP' unless cpl.id == item.id

        cpl
      end

      raise InvalidPackage, 'No CPL found in package' if compositions.empty?
    end
  end
end
