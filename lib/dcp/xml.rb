# frozen_string_literal: true
require_relative 'errors'
require 'rexml/document'
require 'pathname'

module DCP
  # Deliberately reads direct children in their parent's namespace, not //local-name().
  module XML
    NAMESPACES = {
      'AssetMap' => {
        'http://www.smpte-ra.org/schemas/429-9/2007/AM' => :smpte,
        'http://www.digicine.com/PROTO-ASDCP-AM-20040311#' => :interop
      },
      'PackingList' => {
        'http://www.smpte-ra.org/schemas/429-8/2007/PKL' => :smpte,
        'http://www.digicine.com/PROTO-ASDCP-PKL-20040311#' => :interop
      },
      'CompositionPlaylist' => {
        'http://www.smpte-ra.org/schemas/429-7/2006/CPL' => :smpte,
        'http://www.digicine.com/PROTO-ASDCP-CPL-20040511#' => :interop
      }
    }.freeze
    MAX_BYTES = 16 * 1024 * 1024

    module_function

    def parse(xml)
      raise InvalidXML, 'XML exceeds 16 MiB limit' if xml.bytesize > MAX_BYTES
      # Parse first to catch encodings such as UTF-16; reject all DTDs/entities before reading text.
      doc = REXML::Document.new(xml)
      raise InvalidXML, 'DOCTYPE is not supported' if doc.doctype
      raise InvalidXML, 'Missing document root' unless doc.root
      doc.root
    rescue REXML::ParseException, REXML::UndefinedNamespaceException => e
      raise InvalidXML, e.message.lines.first.to_s.strip
    end

    def read(path)
      File.open(path, 'rb') { |io| parse(io.read(MAX_BYTES + 1)) }
    rescue Errno::ENOENT => e
      raise MissingAsset, e.message
    end

    def standard(root, name)
      raise InvalidXML, "Expected #{name}, got #{root.name}" unless root.name == name

      result = NAMESPACES.fetch(name)[root.namespace]

      raise UnsupportedFormat, "Unsupported #{name} namespace: #{root.namespace}" unless result

      result
    end

    def children(node, name, namespace: node.namespace)
      node.elements.select { |el| el.name == name && el.namespace == namespace }
    end

    def child(node, name, required: true, namespace: node.namespace)
      found = children(node, name, namespace: namespace)

      raise InvalidXML, "Duplicate #{name} in #{node.name}" if found.size > 1
      raise InvalidXML, "Missing #{name} in #{node.name}" if required && found.empty?

      found.first
    end

    def text(node, name, required: true, namespace: node.namespace)
      el = child(node, name, required: required, namespace: namespace)
      return nil unless el

      value = el.texts.map(&:value).join.strip

      raise InvalidXML, "Empty #{name}" if value.empty?

      value
    end

    def integer(node, name, default: nil, min: 0)
      value = text(node, name, required: default.nil?)
      return default if value.nil?

      raise InvalidXML, "Invalid integer #{name}: #{value}" unless value.match?(/\A\d+\z/)

      result = Integer(value, 10)

      raise InvalidXML, "#{name} must be >= #{min}" if result < min

      result
    end

    def uuid(value)
      id = value.to_s.sub(/\Aurn:uuid:/i, '').downcase

      raise InvalidXML, "Invalid UUID: #{value}" unless id.match?(/\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/)

      id.freeze
    end

    def id(node, name = 'Id', required: true)
      value = text(node, name, required: required)
      value && uuid(value)
    end
  end
end
